use alto_client::{DEFAULT_MAX_BLOCK_SIZE, LATEST, UPLOAD_OVERHEAD};
use alto_types::{Block, Finalized, Kind, Notarized, Scheme, Seed};
use axum::{
    body::Bytes,
    extract::{ws::WebSocketUpgrade, DefaultBodyLimit, Path, State as AxumState},
    http::StatusCode,
    response::IntoResponse,
    routing::{get, post},
    Router,
};
use commonware_codec::{Decode, DecodeExt, Encode, EncodeSize, FixedSize, RangeCfg, Write};
use commonware_consensus::{types::View, Viewable};
use commonware_cryptography::{sha256::Digest, Digestible};
use commonware_formatting::from_hex;
use commonware_parallel::Strategy;
use futures::{SinkExt, StreamExt};
use std::{
    collections::BTreeMap,
    sync::{Arc, RwLock},
};
use tokio::sync::broadcast;
use tower_http::cors::CorsLayer;

mod store;

use store::{SqliteStore, SubmitError};

/// Capacity of the consensus broadcast channel feeding WebSocket subscribers.
const CONSENSUS_CHANNEL_CAPACITY: usize = 1024;

pub struct State<C: Scheme> {
    seeds: BTreeMap<View, Seed>,
    notarizations: BTreeMap<View, Notarized<C>>,
    finalizations: BTreeMap<View, Finalized<C>>,
    finalized_height_to_view: BTreeMap<u64, View>,
    blocks_by_digest: BTreeMap<Digest, Block>,
}

impl<C: Scheme> Default for State<C> {
    fn default() -> Self {
        Self {
            seeds: BTreeMap::new(),
            notarizations: BTreeMap::new(),
            finalizations: BTreeMap::new(),
            finalized_height_to_view: BTreeMap::new(),
            blocks_by_digest: BTreeMap::new(),
        }
    }
}

#[derive(Clone)]
pub struct Indexer<C: Scheme, S: Strategy> {
    scheme: C,
    state: Arc<RwLock<State<C>>>,
    consensus_tx: broadcast::Sender<Bytes>,
    strategy: S,
    block_codec_config: RangeCfg<usize>,
    max_upload_size: usize,
    sqlite: Option<Arc<SqliteStore>>,
}

impl<C: Scheme, S: Strategy> Indexer<C, S> {
    pub fn new(scheme: C, strategy: S) -> Self {
        let (consensus_tx, _) = broadcast::channel(CONSENSUS_CHANNEL_CAPACITY);
        let state = Arc::new(RwLock::new(State::default()));

        Self {
            scheme,
            state,
            consensus_tx,
            strategy,
            block_codec_config: Block::unbounded_codec_config(),
            max_upload_size: UPLOAD_OVERHEAD + DEFAULT_MAX_BLOCK_SIZE,
            sqlite: None,
        }
    }

    /// Persist accepted artifacts at `path`. Absent database keeps the in-memory maps.
    ///
    /// Fails if `path`'s parent is missing, or if the file was written for a different
    /// identity, certificate mode, block size, or pinned Alto commit.
    pub fn with_database(
        mut self,
        path: impl AsRef<std::path::Path>,
        identity: &str,
        certificate_mode: &str,
        block_size: Option<u32>,
    ) -> Result<Self, SubmitError> {
        self.sqlite = Some(Arc::new(SqliteStore::open(
            path.as_ref(),
            identity,
            certificate_mode,
            block_size,
        )?));
        Ok(self)
    }

    /// Configure HTTP upload decoding to reject payloads larger than `block_size` and size the
    /// request body limit accordingly.
    pub fn with_block_size(mut self, block_size: u32) -> Self {
        self.block_codec_config = Block::codec_config(block_size);
        self.max_upload_size = usize::try_from(block_size)
            .expect("block size is unsupported on this platform")
            .checked_add(UPLOAD_OVERHEAD)
            .expect("upload size is unsupported on this platform");
        self
    }

    /// Codec configuration used to decode uploaded blocks.
    pub fn block_codec_config(&self) -> &RangeCfg<usize> {
        &self.block_codec_config
    }

    /// Largest request body accepted by the upload endpoints.
    pub fn max_upload_size(&self) -> usize {
        self.max_upload_size
    }

    pub fn submit_seed(&self, seed: Seed) -> Result<(), SubmitError> {
        let view = seed.view().get();
        if self.seed_known(view)? {
            return Ok(());
        }
        if !self.scheme.verify_seed(&seed) {
            return Err(SubmitError::Unauthorized);
        }
        let inserted = match &self.sqlite {
            Some(store) => store.insert_seed(view, &seed.encode())?,
            None => {
                let mut state = self.state.write().unwrap();
                state.seeds.insert(seed.view(), seed.clone()).is_none()
            }
        };
        if !inserted {
            return Ok(());
        }
        let mut data = vec![0u8; u8::SIZE + seed.encode_size()];
        data[0] = Kind::Seed as u8;
        seed.write(&mut data[1..].as_mut());
        let _ = self.consensus_tx.send(data.into());
        Ok(())
    }

    pub fn get_seed(&self, query: &str) -> Result<Option<Vec<u8>>, SubmitError> {
        if let Some(store) = &self.sqlite {
            return match parse_view(query) {
                ViewQuery::Latest => store.get_seed(None),
                ViewQuery::Index(view) => store.get_seed(Some(view)),
                ViewQuery::Invalid => Ok(None),
            };
        }
        let state = self.state.read().unwrap();
        let seed = match parse_view(query) {
            ViewQuery::Latest => state.seeds.last_key_value().map(|(_, seed)| seed.clone()),
            ViewQuery::Index(view) => state.seeds.get(&View::new(view)).cloned(),
            ViewQuery::Invalid => None,
        };
        Ok(seed.map(|seed| seed.encode().to_vec()))
    }

    pub fn submit_notarization(&self, notarized: Notarized<C>) -> Result<(), SubmitError> {
        let view = notarized.proof.view().get();
        if self.notarization_known(view)? {
            return Ok(());
        }
        if !notarized.verify(&self.scheme, &self.strategy) {
            return Err(SubmitError::Unauthorized);
        }
        let inserted = match &self.sqlite {
            Some(store) => store.insert_notarization(
                view,
                digest_bytes(&notarized.block.digest()),
                &notarized.encode(),
                &notarized.block.encode(),
            )?,
            None => {
                let mut state = self.state.write().unwrap();
                if state
                    .notarizations
                    .insert(notarized.proof.view(), notarized.clone())
                    .is_some()
                {
                    false
                } else {
                    state
                        .blocks_by_digest
                        .insert(notarized.block.digest(), notarized.block.clone());
                    true
                }
            }
        };
        if !inserted {
            return Ok(());
        }
        let mut data = vec![0u8; u8::SIZE + notarized.encode_size()];
        data[0] = Kind::Notarization as u8;
        notarized.write(&mut data[1..].as_mut());
        let _ = self.consensus_tx.send(data.into());
        Ok(())
    }

    pub fn get_notarization(&self, query: &str) -> Result<Option<Vec<u8>>, SubmitError> {
        if let Some(store) = &self.sqlite {
            return match parse_view(query) {
                ViewQuery::Latest => store.get_notarization(None),
                ViewQuery::Index(view) => store.get_notarization(Some(view)),
                ViewQuery::Invalid => Ok(None),
            };
        }
        let state = self.state.read().unwrap();
        let notarized = match parse_view(query) {
            ViewQuery::Latest => state
                .notarizations
                .last_key_value()
                .map(|(_, notarized)| notarized.clone()),
            ViewQuery::Index(view) => state.notarizations.get(&View::new(view)).cloned(),
            ViewQuery::Invalid => None,
        };
        Ok(notarized.map(|notarized| notarized.encode().to_vec()))
    }

    pub fn submit_finalization(&self, finalized: Finalized<C>) -> Result<(), SubmitError> {
        let view = finalized.proof.view().get();
        if self.finalization_known(view)? {
            return Ok(());
        }
        if !finalized.verify(&self.scheme, &self.strategy) {
            return Err(SubmitError::Unauthorized);
        }
        let inserted = match &self.sqlite {
            Some(store) => store.insert_finalization(
                view,
                finalized.block.height.get(),
                digest_bytes(&finalized.block.digest()),
                &finalized.encode(),
                &finalized.block.encode(),
            )?,
            None => {
                let mut state = self.state.write().unwrap();
                if state
                    .finalizations
                    .insert(finalized.proof.view(), finalized.clone())
                    .is_some()
                {
                    false
                } else {
                    state
                        .finalized_height_to_view
                        .insert(finalized.block.height.get(), finalized.proof.view());
                    state
                        .blocks_by_digest
                        .insert(finalized.block.digest(), finalized.block.clone());
                    true
                }
            }
        };
        if !inserted {
            return Ok(());
        }
        let mut data = vec![0u8; u8::SIZE + finalized.encode_size()];
        data[0] = Kind::Finalization as u8;
        finalized.write(&mut data[1..].as_mut());
        let _ = self.consensus_tx.send(data.into());
        Ok(())
    }

    pub fn get_finalization(&self, query: &str) -> Result<Option<Vec<u8>>, SubmitError> {
        if let Some(store) = &self.sqlite {
            return match parse_view(query) {
                ViewQuery::Latest => store.get_finalization(None),
                ViewQuery::Index(view) => store.get_finalization(Some(view)),
                ViewQuery::Invalid => Ok(None),
            };
        }
        let state = self.state.read().unwrap();
        let finalized = match parse_view(query) {
            ViewQuery::Latest => state
                .finalizations
                .last_key_value()
                .map(|(_, finalized)| finalized.clone()),
            ViewQuery::Index(view) => state.finalizations.get(&View::new(view)).cloned(),
            ViewQuery::Invalid => None,
        };
        Ok(finalized.map(|finalized| finalized.encode().to_vec()))
    }

    pub fn get_block(&self, query: &str) -> Result<Option<Vec<u8>>, SubmitError> {
        if let Some(store) = &self.sqlite {
            return self.get_block_db(store, query);
        }
        let state = self.state.read().unwrap();
        if query == LATEST {
            return Ok(state
                .finalizations
                .last_key_value()
                .map(|(_, finalized)| finalized.encode().to_vec()));
        }
        let Some(raw) = from_hex(query) else {
            return Ok(None);
        };
        if raw.len() == u64::SIZE {
            let Ok(index) = u64::decode(raw.as_slice()) else {
                return Ok(None);
            };
            return Ok(state
                .finalized_height_to_view
                .get(&index)
                .and_then(|view| state.finalizations.get(view))
                .map(|finalized| finalized.encode().to_vec()));
        }
        if raw.len() == Digest::SIZE {
            let Ok(digest) = Digest::decode(raw.as_slice()) else {
                return Ok(None);
            };
            return Ok(state
                .blocks_by_digest
                .get(&digest)
                .map(|block| block.encode().to_vec()));
        }
        Ok(None)
    }

    pub fn submit_block(&self, block: Block) -> Result<(), SubmitError> {
        if let Some(store) = &self.sqlite {
            return store.upsert_block(digest_bytes(&block.digest()), &block.encode());
        }
        let mut state = self.state.write().unwrap();
        state.blocks_by_digest.insert(block.digest(), block);
        Ok(())
    }

    fn seed_known(&self, view: u64) -> Result<bool, SubmitError> {
        if let Some(store) = &self.sqlite {
            return store.seed_exists(view);
        }
        Ok(self
            .state
            .read()
            .unwrap()
            .seeds
            .contains_key(&View::new(view)))
    }

    fn notarization_known(&self, view: u64) -> Result<bool, SubmitError> {
        if let Some(store) = &self.sqlite {
            return store.notarization_exists(view);
        }
        Ok(self
            .state
            .read()
            .unwrap()
            .notarizations
            .contains_key(&View::new(view)))
    }

    fn finalization_known(&self, view: u64) -> Result<bool, SubmitError> {
        if let Some(store) = &self.sqlite {
            return store.finalization_exists(view);
        }
        Ok(self
            .state
            .read()
            .unwrap()
            .finalizations
            .contains_key(&View::new(view)))
    }

    fn get_block_db(
        &self,
        store: &SqliteStore,
        query: &str,
    ) -> Result<Option<Vec<u8>>, SubmitError> {
        if query == LATEST {
            return store.get_finalization(None);
        }
        let Some(raw) = from_hex(query) else {
            return Ok(None);
        };
        if raw.len() == u64::SIZE {
            let Ok(index) = u64::decode(raw.as_slice()) else {
                return Ok(None);
            };
            return store.get_finalization_by_height(index);
        }
        if raw.len() == Digest::SIZE {
            return store.get_block(&raw);
        }
        Ok(None)
    }

    pub fn consensus_subscriber(&self) -> broadcast::Receiver<Bytes> {
        self.consensus_tx.subscribe()
    }
}

enum ViewQuery {
    Latest,
    Index(u64),
    Invalid,
}

fn parse_view(query: &str) -> ViewQuery {
    if query == LATEST {
        return ViewQuery::Latest;
    }
    let Some(raw) = from_hex(query) else {
        return ViewQuery::Invalid;
    };
    match u64::decode(raw.as_slice()) {
        Ok(view) => ViewQuery::Index(view),
        Err(_) => ViewQuery::Invalid,
    }
}

fn digest_bytes(digest: &Digest) -> &[u8] {
    digest.as_ref()
}

#[allow(dead_code, clippy::large_enum_variant)]
pub enum BlockResult<C: Scheme> {
    Block(Block),
    Finalized(Finalized<C>),
}

pub struct Api<C: Scheme, S: Strategy> {
    indexer: Arc<Indexer<C, S>>,
}

impl<C: Scheme, S: Strategy> Api<C, S> {
    pub fn new(indexer: Arc<Indexer<C, S>>) -> Self {
        Self { indexer }
    }

    pub fn router(self) -> Router {
        let max_upload_size = self.indexer.max_upload_size();
        Router::new()
            .route("/health", get(health_check))
            .route("/seed", post(seed_upload))
            .route("/seed/{query}", get(seed_get))
            .route("/notarization", post(notarization_upload))
            .route("/notarization/{query}", get(notarization_get))
            .route("/finalization", post(finalization_upload))
            .route("/finalization/{query}", get(finalization_get))
            .route("/block", post(block_upload))
            .route("/block/{query}", get(block_get))
            .route("/consensus/ws", get(consensus_ws))
            .layer(DefaultBodyLimit::max(max_upload_size))
            .layer(CorsLayer::permissive())
            .with_state(self.indexer)
    }
}

async fn health_check() -> impl IntoResponse {
    (StatusCode::OK, "ok")
}

async fn seed_upload<C: Scheme, S: Strategy>(
    AxumState(indexer): AxumState<Arc<Indexer<C, S>>>,
    body: Bytes,
) -> impl IntoResponse {
    match Seed::decode(&mut body.as_ref()) {
        Ok(seed) => match indexer.submit_seed(seed) {
            Ok(()) => StatusCode::OK,
            Err(SubmitError::Unauthorized) => StatusCode::UNAUTHORIZED,
            Err(SubmitError::Store(_)) => StatusCode::INTERNAL_SERVER_ERROR,
        },
        Err(_) => StatusCode::BAD_REQUEST,
    }
}

async fn seed_get<C: Scheme, S: Strategy>(
    AxumState(indexer): AxumState<Arc<Indexer<C, S>>>,
    Path(query): Path<String>,
) -> impl IntoResponse {
    match indexer.get_seed(&query) {
        Ok(Some(seed)) => (StatusCode::OK, seed).into_response(),
        Ok(None) => StatusCode::NOT_FOUND.into_response(),
        Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    }
}

async fn notarization_upload<C: Scheme, S: Strategy>(
    AxumState(indexer): AxumState<Arc<Indexer<C, S>>>,
    body: Bytes,
) -> impl IntoResponse {
    match Notarized::<C>::decode_cfg(body.as_ref(), indexer.block_codec_config()) {
        Ok(notarized) => match indexer.submit_notarization(notarized) {
            Ok(()) => StatusCode::OK,
            Err(SubmitError::Unauthorized) => StatusCode::UNAUTHORIZED,
            Err(SubmitError::Store(_)) => StatusCode::INTERNAL_SERVER_ERROR,
        },
        Err(_) => StatusCode::BAD_REQUEST,
    }
}

async fn notarization_get<C: Scheme, S: Strategy>(
    AxumState(indexer): AxumState<Arc<Indexer<C, S>>>,
    Path(query): Path<String>,
) -> impl IntoResponse {
    match indexer.get_notarization(&query) {
        Ok(Some(notarized)) => (StatusCode::OK, notarized).into_response(),
        Ok(None) => StatusCode::NOT_FOUND.into_response(),
        Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    }
}

async fn finalization_upload<C: Scheme, S: Strategy>(
    AxumState(indexer): AxumState<Arc<Indexer<C, S>>>,
    body: Bytes,
) -> impl IntoResponse {
    match Finalized::<C>::decode_cfg(body.as_ref(), indexer.block_codec_config()) {
        Ok(finalized) => match indexer.submit_finalization(finalized) {
            Ok(()) => StatusCode::OK,
            Err(SubmitError::Unauthorized) => StatusCode::UNAUTHORIZED,
            Err(SubmitError::Store(_)) => StatusCode::INTERNAL_SERVER_ERROR,
        },
        Err(_) => StatusCode::BAD_REQUEST,
    }
}

async fn finalization_get<C: Scheme, S: Strategy>(
    AxumState(indexer): AxumState<Arc<Indexer<C, S>>>,
    Path(query): Path<String>,
) -> impl IntoResponse {
    match indexer.get_finalization(&query) {
        Ok(Some(finalized)) => (StatusCode::OK, finalized).into_response(),
        Ok(None) => StatusCode::NOT_FOUND.into_response(),
        Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    }
}

async fn block_upload<C: Scheme, S: Strategy>(
    AxumState(indexer): AxumState<Arc<Indexer<C, S>>>,
    body: Bytes,
) -> impl IntoResponse {
    match Block::decode_cfg(body.as_ref(), indexer.block_codec_config()) {
        Ok(block) => match indexer.submit_block(block) {
            Ok(()) => StatusCode::OK,
            Err(_) => StatusCode::INTERNAL_SERVER_ERROR,
        },
        Err(_) => StatusCode::BAD_REQUEST,
    }
}

async fn block_get<C: Scheme, S: Strategy>(
    AxumState(indexer): AxumState<Arc<Indexer<C, S>>>,
    Path(query): Path<String>,
) -> impl IntoResponse {
    match indexer.get_block(&query) {
        Ok(Some(body)) => (StatusCode::OK, body).into_response(),
        Ok(None) => StatusCode::NOT_FOUND.into_response(),
        Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    }
}

async fn consensus_ws<C: Scheme, S: Strategy>(
    AxumState(indexer): AxumState<Arc<Indexer<C, S>>>,
    ws: WebSocketUpgrade,
) -> impl IntoResponse {
    ws.on_upgrade(move |socket| handle_consensus_ws(socket, indexer))
}

async fn handle_consensus_ws<C: Scheme, S: Strategy>(
    socket: axum::extract::ws::WebSocket,
    indexer: Arc<Indexer<C, S>>,
) {
    let (mut sender, _receiver) = socket.split();
    let mut consensus = indexer.consensus_subscriber();

    loop {
        let data = match consensus.recv().await {
            Ok(data) => data,
            // Keep streaming from the current position when a slow subscriber misses artifacts.
            Err(broadcast::error::RecvError::Lagged(skipped)) => {
                tracing::debug!(skipped, "consensus subscriber lagged");
                continue;
            }
            Err(broadcast::error::RecvError::Closed) => break,
        };
        if sender
            .send(axum::extract::ws::Message::Binary(data))
            .await
            .is_err()
        {
            break;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{SqliteStore, StatusCode, SubmitError, *};
    use alto_client::{Client, ClientBuilder, IndexQuery, Query};
    use alto_types::{Context, Identity, Seedable, StandardScheme, VrfScheme, EPOCH, NAMESPACE};
    use commonware_consensus::{
        simplex::{
            scheme::bls12381_threshold::{standard, vrf as bls12381_threshold},
            types::{Finalization, Finalize, Notarization, Notarize, Proposal},
        },
        types::{Height, Round, View},
        Viewable,
    };
    use commonware_cryptography::{
        bls12381::primitives::variant::MinSig, certificate::mocks::Fixture, ed25519, sha256,
        Digest, Digestible, Hasher, Sha256, Signer,
    };
    use commonware_parallel::Sequential;
    use commonware_utils::non_empty;
    use futures::StreamExt;
    use rand::{rngs::StdRng, SeedableRng};
    use rcgen::{generate_simple_self_signed, CertifiedKey, KeyPair};
    use rustls::pki_types::{CertificateDer, PrivateKeyDer};
    use std::net::SocketAddr;
    use tokio::net::TcpListener;
    use tokio_rustls::TlsAcceptor;
    use tower::ServiceExt;

    /// Test context containing common setup for indexer tests.
    struct TestContext {
        schemes: Vec<VrfScheme>,
        client: Client<Sequential, VrfScheme>,
    }

    impl TestContext {
        /// Create a new test context with a running server and client.
        async fn new() -> Self {
            let (schemes, identity) = fixture(0);

            let (addr, _) = start_server(schemes[0].clone(), Sequential).await;
            let client = ClientBuilder::new(
                &format!("http://{addr}"),
                VrfScheme::certificate_verifier(NAMESPACE, identity),
                Sequential,
            )
            .build();
            wait_for_ready(&client).await;

            Self { schemes, client }
        }

        /// Create a test block with standard parameters.
        fn test_block(&self) -> Block {
            let context = Context {
                round: Round::new(EPOCH, View::new(1)),
                leader: ed25519::PrivateKey::from_seed(0).public_key(),
                parent: (View::new(0), sha256::Digest::EMPTY),
            };
            Block::new(
                context,
                Sha256::hash(&[b"genesis"]),
                Height::new(1),
                1000,
                Bytes::new(),
            )
        }

        /// Create a proposal for the given block at view 1.
        fn proposal(&self, block: &Block) -> Proposal<sha256::Digest> {
            Proposal::new(
                Round::new(EPOCH, View::new(1)),
                View::new(0),
                block.digest(),
            )
        }

        /// Create a seed by first creating a notarization.
        fn seed(&self) -> Seed {
            let block = self.test_block();
            let proposal = self.proposal(&block);
            create_notarization(&self.schemes, proposal).seed().unwrap()
        }

        /// Create a notarized block.
        fn notarized(&self) -> Notarized<VrfScheme> {
            let block = self.test_block();
            let proposal = self.proposal(&block);
            Notarized::new(create_notarization(&self.schemes, proposal), block)
        }

        /// Create a finalized block.
        fn finalized(&self) -> Finalized<VrfScheme> {
            let block = self.test_block();
            let proposal = self.proposal(&block);
            Finalized::new(create_finalization(&self.schemes, proposal), block)
        }
    }

    /// Build a finalized block at `view` (height == view) carrying `payload`.
    fn finalized_with_payload<C: Scheme>(schemes: &[C], view: u64, payload: Bytes) -> Finalized<C> {
        let context = Context {
            round: Round::new(EPOCH, View::new(view)),
            leader: ed25519::PrivateKey::from_seed(0).public_key(),
            parent: (View::new(view - 1), sha256::Digest::EMPTY),
        };
        let block = Block::new(
            context,
            Sha256::hash(&[format!("parent-{view}").as_bytes()]),
            Height::new(view),
            view * 1_000,
            payload,
        );
        let proposal = Proposal::new(
            Round::new(EPOCH, View::new(view)),
            View::new(view - 1),
            block.digest(),
        );
        Finalized::new(create_finalization(schemes, proposal), block)
    }

    #[test]
    fn block_size_bounds_uploads() {
        let (schemes, _) = fixture(0);
        let finalized = finalized_with_payload(&schemes, 1, Bytes::new());
        let encoded = finalized.encode();

        let unbounded = Indexer::new(schemes[0].clone(), Sequential);
        assert!(Finalized::<VrfScheme>::decode_cfg(
            encoded.clone(),
            unbounded.block_codec_config()
        )
        .is_ok());
        assert_eq!(
            unbounded.max_upload_size(),
            UPLOAD_OVERHEAD + DEFAULT_MAX_BLOCK_SIZE
        );

        let exact = Indexer::new(schemes[0].clone(), Sequential).with_block_size(0);
        assert!(
            Finalized::<VrfScheme>::decode_cfg(encoded.clone(), exact.block_codec_config()).is_ok()
        );
        assert_eq!(exact.max_upload_size(), UPLOAD_OVERHEAD);

        // A block larger than the configured size fails to decode, before any verification.
        let oversized = finalized_with_payload(&schemes, 1, Bytes::from_static(&[1, 2]));
        let bounded = Indexer::new(schemes[0].clone(), Sequential).with_block_size(1);
        assert!(Finalized::<VrfScheme>::decode_cfg(
            oversized.encode(),
            bounded.block_codec_config()
        )
        .is_err());
        assert!(Finalized::<VrfScheme>::decode_cfg(
            oversized.encode(),
            Indexer::new(schemes[0].clone(), Sequential)
                .with_block_size(2)
                .block_codec_config()
        )
        .is_ok());
        assert_eq!(bounded.max_upload_size(), UPLOAD_OVERHEAD + 1);
    }

    fn create_notarization<C: Scheme>(
        schemes: &[C],
        proposal: Proposal<sha256::Digest>,
    ) -> alto_types::Notarization<C> {
        let notarizes: Vec<_> = schemes
            .iter()
            .map(|scheme| Notarize::sign(scheme, proposal.clone()).unwrap())
            .collect();
        Notarization::from_notarizes(&schemes[0], non_empty![@&notarizes], &Sequential).unwrap()
    }

    fn create_finalization<C: Scheme>(
        schemes: &[C],
        proposal: Proposal<sha256::Digest>,
    ) -> alto_types::Finalization<C> {
        let finalizes: Vec<_> = schemes
            .iter()
            .map(|scheme| Finalize::sign(scheme, proposal.clone()).unwrap())
            .collect();
        Finalization::from_finalizes(&schemes[0], non_empty![@&finalizes], &Sequential).unwrap()
    }

    async fn start_server<C: Scheme>(
        scheme: C,
        strategy: impl Strategy,
    ) -> (SocketAddr, tokio::task::JoinHandle<()>) {
        let indexer = Arc::new(Indexer::new(scheme, strategy));
        let api = Api::new(indexer);
        let app = api.router();

        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();

        let handle = tokio::spawn(async move {
            axum::serve(listener, app).await.unwrap();
        });

        (addr, handle)
    }

    async fn wait_for_ready<C: Scheme>(client: &Client<Sequential, C>) {
        loop {
            if client.health().await.is_ok() {
                return;
            }
            tokio::time::sleep(tokio::time::Duration::from_millis(10)).await;
        }
    }

    fn fixture(seed: u64) -> (Vec<VrfScheme>, Identity) {
        let mut rng = StdRng::seed_from_u64(seed);
        let Fixture { schemes, .. } =
            bls12381_threshold::fixture::<MinSig, _>(&mut rng, NAMESPACE, 4);
        let identity = *schemes[0].identity();
        (schemes, identity)
    }

    #[tokio::test]
    async fn test_seed_operations() {
        let ctx = TestContext::new().await;
        let seed = ctx.seed();

        ctx.client.seed_upload(seed.clone()).await.unwrap();

        let retrieved = ctx.client.seed_get(IndexQuery::Latest).await.unwrap();
        assert_eq!(retrieved.view(), seed.view());

        let retrieved = ctx.client.seed_get(IndexQuery::Index(1)).await.unwrap();
        assert_eq!(retrieved.view().get(), 1);
    }

    #[tokio::test]
    async fn test_notarization_operations() {
        let ctx = TestContext::new().await;
        let notarized = ctx.notarized();

        ctx.client.notarized_upload(notarized).await.unwrap();

        let retrieved = ctx.client.notarized_get(IndexQuery::Latest).await.unwrap();
        assert_eq!(retrieved.proof.view().get(), 1);

        let retrieved = ctx
            .client
            .notarized_get(IndexQuery::Index(1))
            .await
            .unwrap();
        assert_eq!(retrieved.proof.view().get(), 1);
    }

    #[tokio::test]
    async fn test_finalization_operations() {
        let ctx = TestContext::new().await;
        let finalized = ctx.finalized();

        ctx.client.finalized_upload(finalized).await.unwrap();

        let retrieved = ctx.client.finalized_get(IndexQuery::Latest).await.unwrap();
        assert_eq!(retrieved.proof.view().get(), 1);

        let retrieved = ctx
            .client
            .finalized_get(IndexQuery::Index(1))
            .await
            .unwrap();
        assert_eq!(retrieved.proof.view().get(), 1);
    }

    #[tokio::test]
    async fn test_standard_certificate_operations() {
        let mut rng = StdRng::seed_from_u64(2);
        let Fixture { schemes, .. } = standard::fixture::<MinSig, _>(&mut rng, NAMESPACE, 4);
        let identity = *schemes[0].identity();
        let (addr, _handle) = start_server(schemes[0].clone(), Sequential).await;
        let client = ClientBuilder::new(
            &format!("http://{addr}"),
            StandardScheme::certificate_verifier(NAMESPACE, identity),
            Sequential,
        )
        .build();
        wait_for_ready(&client).await;

        let finalized = finalized_with_payload(&schemes, 1, Bytes::new());
        let notarized = Notarized::new(
            create_notarization(&schemes, finalized.proof.proposal.clone()),
            finalized.block.clone(),
        );

        client.notarized_upload(notarized).await.unwrap();
        client.finalized_upload(finalized).await.unwrap();
        assert_eq!(
            client
                .notarized_get(IndexQuery::Latest)
                .await
                .unwrap()
                .proof
                .view()
                .get(),
            1
        );
        assert_eq!(
            client
                .finalized_get(IndexQuery::Latest)
                .await
                .unwrap()
                .proof
                .view()
                .get(),
            1
        );
    }

    #[tokio::test]
    async fn test_block_retrieval() {
        let ctx = TestContext::new().await;
        let block = ctx.test_block();
        let finalized = ctx.finalized();

        ctx.client.finalized_upload(finalized).await.unwrap();

        // Test retrieval by latest
        let payload = ctx.client.block_get(Query::Latest).await.unwrap();
        match payload {
            alto_client::consensus::Payload::Finalized(f) => {
                assert_eq!(f.block.height.get(), 1);
            }
            _ => panic!("Expected finalized block"),
        }

        // Test retrieval by index
        let payload = ctx.client.block_get(Query::Index(1)).await.unwrap();
        match payload {
            alto_client::consensus::Payload::Finalized(f) => {
                assert_eq!(f.block.height.get(), 1);
            }
            _ => panic!("Expected finalized block"),
        }

        // Test retrieval by digest
        let payload = ctx
            .client
            .block_get(Query::Digest(block.digest()))
            .await
            .unwrap();
        match payload {
            alto_client::consensus::Payload::Block(b) => {
                assert_eq!(b.digest(), block.digest());
            }
            _ => panic!("Expected block"),
        }
    }

    #[tokio::test]
    async fn test_block_upload() {
        let ctx = TestContext::new().await;
        let block = ctx.test_block();
        let digest = block.digest();

        ctx.client.block_upload(block).await.unwrap();

        let payload = ctx.client.block_get(Query::Digest(digest)).await.unwrap();
        match payload {
            alto_client::consensus::Payload::Block(b) => {
                assert_eq!(b.digest(), digest);
            }
            _ => panic!("Expected block"),
        }
    }

    #[tokio::test]
    async fn large_block_uploads_stream_to_rust_clients() {
        let (schemes, identity) = fixture(0);
        let indexer = Arc::new(
            Indexer::new(schemes[0].clone(), Sequential).with_block_size(64 * 1024 * 1024),
        );
        let app = Api::new(indexer.clone()).router();
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
        let client = ClientBuilder::new(
            &format!("http://{addr}"),
            VrfScheme::certificate_verifier(NAMESPACE, identity),
            Sequential,
        )
        .with_block_size(64 * 1024 * 1024)
        .build();
        let mut stream = client.listen().await.unwrap();
        while indexer.consensus_tx.receiver_count() == 0 {
            tokio::task::yield_now().await;
        }

        // The message includes the certificate and block fields beyond the 64 MiB payload.
        let finalized = finalized_with_payload(&schemes, 1, Bytes::from(vec![7; 64 * 1024 * 1024]));
        client.finalized_upload(finalized.clone()).await.unwrap();
        match stream.next().await.unwrap().unwrap() {
            alto_client::consensus::Message::Finalization(received) => {
                assert_eq!(received, finalized);
            }
            _ => panic!("expected finalization"),
        }
        server.abort();
    }

    #[tokio::test]
    async fn test_websocket_streaming() {
        let ctx = TestContext::new().await;
        let seed = ctx.seed();

        let mut stream = ctx.client.listen().await.unwrap();

        // Signal that websocket is connected, then upload the seed
        let (tx, rx) = tokio::sync::oneshot::channel();
        let client = ctx.client.clone();
        tokio::spawn(async move {
            rx.await.unwrap();
            client.seed_upload(seed).await.unwrap();
        });

        // Signal ready and wait for the seed message
        tx.send(()).unwrap();
        if let Some(Ok(msg)) = stream.next().await {
            match msg {
                alto_client::consensus::Message::Seed(s) => {
                    assert_eq!(s.view().get(), 1);
                }
                _ => panic!("Expected seed message"),
            }
        } else {
            panic!("Expected to receive a message");
        }
    }

    #[tokio::test]
    async fn test_identity_verification() {
        // Create two different fixtures
        let (schemes1, _) = fixture(0);
        let (_, identity2) = fixture(1);

        // Start server with schemes1, but create client expecting identity2
        let (addr, _handle) = start_server(schemes1[0].clone(), Sequential).await;
        let client = ClientBuilder::new(
            &format!("http://{addr}"),
            VrfScheme::certificate_verifier(NAMESPACE, identity2),
            Sequential,
        )
        .build();
        wait_for_ready(&client).await;

        // Create a seed signed by schemes1
        let context = Context {
            round: Round::new(EPOCH, View::new(1)),
            leader: ed25519::PrivateKey::from_seed(0).public_key(),
            parent: (View::new(0), sha256::Digest::EMPTY),
        };
        let block = Block::new(
            context,
            Sha256::hash(&[b"genesis"]),
            Height::new(1),
            1000,
            Bytes::new(),
        );
        let proposal = Proposal::new(
            Round::new(EPOCH, View::new(1)),
            View::new(0),
            block.digest(),
        );
        let seed = create_notarization(&schemes1, proposal).seed().unwrap();

        // Server accepts it (signed by schemes1, which server uses)
        client.seed_upload(seed).await.unwrap();

        // Client fails to verify (expects identity2 but seed is signed by schemes1)
        let result = client.seed_get(IndexQuery::Latest).await;
        assert!(result.is_err());
    }

    #[tokio::test]
    async fn test_invalid_signature_rejection() {
        let ctx = TestContext::new().await;

        // Create different schemes (wrong ones)
        let (wrong_schemes, _) = fixture(1);

        // Create a seed with wrong schemes
        let block = ctx.test_block();
        let proposal = ctx.proposal(&block);
        let bad_seed = create_notarization(&wrong_schemes, proposal)
            .seed()
            .unwrap();

        // Server rejects it (signature doesn't match server's identity)
        let result = ctx.client.seed_upload(bad_seed).await;
        assert!(result.is_err());
    }

    fn generate_self_signed_cert() -> CertifiedKey<KeyPair> {
        let subject_alt_names = vec!["localhost".to_string(), "127.0.0.1".to_string()];
        generate_simple_self_signed(subject_alt_names).unwrap()
    }

    async fn start_tls_server(
        scheme: VrfScheme,
        cert_key: &CertifiedKey<KeyPair>,
        strategy: impl Strategy,
    ) -> (SocketAddr, tokio::task::JoinHandle<()>) {
        let indexer = Arc::new(Indexer::new(scheme, strategy));
        let api = Api::new(indexer);
        let app = api.router();

        // Create rustls server config
        let cert_der = CertificateDer::from(cert_key.cert.der().to_vec());
        let key_der = PrivateKeyDer::try_from(cert_key.signing_key.serialize_der()).unwrap();

        let server_config = rustls::ServerConfig::builder_with_provider(Arc::new(
            rustls::crypto::aws_lc_rs::default_provider(),
        ))
        .with_safe_default_protocol_versions()
        .unwrap()
        .with_no_client_auth()
        .with_single_cert(vec![cert_der], key_der)
        .expect("Failed to create server config");
        let tls_acceptor = TlsAcceptor::from(Arc::new(server_config));

        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();

        let handle = tokio::spawn(async move {
            loop {
                let (stream, _) = listener.accept().await.unwrap();
                let tls_acceptor = tls_acceptor.clone();
                let app = app.clone();

                tokio::spawn(async move {
                    let tls_stream = match tls_acceptor.accept(stream).await {
                        Ok(s) => s,
                        Err(_) => return,
                    };

                    let io = hyper_util::rt::TokioIo::new(tls_stream);
                    let service = hyper::service::service_fn(move |req| {
                        let app = app.clone();
                        async move { app.oneshot(req).await }
                    });
                    let _ = hyper_util::server::conn::auto::Builder::new(
                        hyper_util::rt::TokioExecutor::new(),
                    )
                    .serve_connection_with_upgrades(io, service)
                    .await;
                });
            }
        });

        (addr, handle)
    }

    fn create_tls_client(
        addr: SocketAddr,
        identity: Identity,
        cert_key: &CertifiedKey<KeyPair>,
    ) -> Client<Sequential, VrfScheme> {
        ClientBuilder::new(
            &format!("https://{addr}"),
            VrfScheme::certificate_verifier(NAMESPACE, identity),
            Sequential,
        )
        .with_tls_cert(cert_key.cert.der().to_vec())
        .build()
    }

    #[tokio::test]
    async fn test_tls_https_connection() {
        let cert_key = generate_self_signed_cert();

        let (schemes, identity) = fixture(0);

        let (addr, handle) = start_tls_server(schemes[0].clone(), &cert_key, Sequential).await;
        let client = create_tls_client(addr, identity, &cert_key);
        wait_for_ready(&client).await;

        // Create and upload a seed
        let context = Context {
            round: Round::new(EPOCH, View::new(1)),
            leader: ed25519::PrivateKey::from_seed(0).public_key(),
            parent: (View::new(0), sha256::Digest::EMPTY),
        };
        let block = Block::new(
            context,
            Sha256::hash(&[b"genesis"]),
            Height::new(1),
            1000,
            Bytes::new(),
        );
        let proposal = Proposal::new(
            Round::new(EPOCH, View::new(1)),
            View::new(0),
            block.digest(),
        );
        let seed = create_notarization(&schemes, proposal).seed().unwrap();

        // Test HTTPS POST
        client.seed_upload(seed.clone()).await.unwrap();

        // Test HTTPS GET
        let retrieved = client.seed_get(IndexQuery::Latest).await.unwrap();
        assert_eq!(retrieved.view(), seed.view());

        handle.abort();
    }

    #[tokio::test]
    async fn test_tls_websocket_connection() {
        let cert_key = generate_self_signed_cert();

        let (schemes, identity) = fixture(0);

        let (addr, handle) = start_tls_server(schemes[0].clone(), &cert_key, Sequential).await;
        let client = create_tls_client(addr, identity, &cert_key);
        wait_for_ready(&client).await;

        // Create a seed
        let context = Context {
            round: Round::new(EPOCH, View::new(1)),
            leader: ed25519::PrivateKey::from_seed(0).public_key(),
            parent: (View::new(0), sha256::Digest::EMPTY),
        };
        let block = Block::new(
            context,
            Sha256::hash(&[b"genesis"]),
            Height::new(1),
            1000,
            Bytes::new(),
        );
        let proposal = Proposal::new(
            Round::new(EPOCH, View::new(1)),
            View::new(0),
            block.digest(),
        );
        let seed = create_notarization(&schemes, proposal).seed().unwrap();

        // Connect to WebSocket over TLS
        let mut stream = client.listen().await.unwrap();

        // Signal that websocket is connected, then upload the seed
        let (tx, rx) = tokio::sync::oneshot::channel();
        let upload_client = client.clone();
        tokio::spawn(async move {
            rx.await.unwrap();
            upload_client.seed_upload(seed).await.unwrap();
        });

        // Signal ready and wait for the seed message
        tx.send(()).unwrap();
        if let Some(Ok(msg)) = stream.next().await {
            match msg {
                alto_client::consensus::Message::Seed(s) => {
                    assert_eq!(s.view().get(), 1);
                }
                _ => panic!("Expected seed message"),
            }
        } else {
            panic!("Expected to receive a message");
        }

        handle.abort();
    }

    fn scratch(label: &str) -> std::path::PathBuf {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!(
            "alto-indexer-{label}-{nanos}-{}",
            std::process::id()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn hex_encode(bytes: &[u8]) -> String {
        const HEX: &[u8; 16] = b"0123456789abcdef";
        let mut out = String::with_capacity(bytes.len() * 2);
        for byte in bytes {
            out.push(HEX[(byte >> 4) as usize] as char);
            out.push(HEX[(byte & 0xf) as usize] as char);
        }
        out
    }

    fn seed_at(schemes: &[VrfScheme], view: u64) -> Seed {
        let parent = view.saturating_sub(1);
        let context = Context {
            round: Round::new(EPOCH, View::new(view)),
            leader: ed25519::PrivateKey::from_seed(0).public_key(),
            parent: (View::new(parent), sha256::Digest::EMPTY),
        };
        let block = Block::new(
            context,
            Sha256::hash(&[format!("seed-{view}").as_bytes()]),
            Height::new(1),
            view,
            Bytes::new(),
        );
        let proposal = Proposal::new(
            Round::new(EPOCH, View::new(view)),
            View::new(parent),
            block.digest(),
        );
        create_notarization(schemes, proposal).seed().unwrap()
    }

    fn finalized_at(schemes: &[VrfScheme], view: u64, height: u64) -> Finalized<VrfScheme> {
        let parent = view.saturating_sub(1);
        let context = Context {
            round: Round::new(EPOCH, View::new(view)),
            leader: ed25519::PrivateKey::from_seed(0).public_key(),
            parent: (View::new(parent), sha256::Digest::EMPTY),
        };
        let block = Block::new(
            context,
            Sha256::hash(&[format!("fin-{view}-{height}").as_bytes()]),
            Height::new(height),
            view * 1_000,
            Bytes::new(),
        );
        let proposal = Proposal::new(
            Round::new(EPOCH, View::new(view)),
            View::new(parent),
            block.digest(),
        );
        Finalized::new(create_finalization(schemes, proposal), block)
    }

    #[tokio::test]
    async fn sqlite_persists_across_reopen() {
        let (schemes, _) = fixture(0);
        let dir = scratch("persist");
        let path = dir.join("indexer.sqlite");
        let identity = "id-a";
        let first = finalized_at(&schemes, 1, 7);
        let second = finalized_at(&schemes, 2, 7);
        let first_bytes = first.encode();
        let second_bytes = second.encode();
        let second_block = second.block.encode();
        let loose = first.block.clone();
        let loose_bytes = loose.encode();
        let seed = seed_at(&schemes, 3);
        let notarized = Notarized::new(
            create_notarization(&schemes, first.proof.proposal.clone()),
            first.block.clone(),
        );
        println!(
            "ckrd_measure seed_encode_bytes={} notarization_encode_bytes={} finalization_encode_bytes={} block_encode_bytes={}",
            seed.encode().len(),
            notarized.encode().len(),
            second_bytes.len(),
            second_block.len()
        );

        {
            let indexer = Indexer::new(schemes[0].clone(), Sequential)
                .with_database(&path, identity, "vrf", Some(0))
                .unwrap();
            let mut live = indexer.consensus_subscriber();
            indexer.submit_finalization(first.clone()).unwrap();
            assert!(live.try_recv().is_ok());
            indexer.submit_finalization(first.clone()).unwrap();
            assert!(live.try_recv().is_err());
            indexer.submit_finalization(second.clone()).unwrap();
            let height = hex_encode(&7u64.to_be_bytes());
            assert_eq!(
                indexer.get_block(&height).unwrap().unwrap(),
                second_bytes,
                "height index is last-insert-wins"
            );
            assert_eq!(
                indexer
                    .get_finalization(&hex_encode(&1u64.to_be_bytes()))
                    .unwrap()
                    .unwrap(),
                first_bytes
            );
            let digest = hex_encode(digest_bytes(&second.block.digest()));
            assert_eq!(indexer.get_block(&digest).unwrap().unwrap(), second_block);
            assert_eq!(indexer.get_block(LATEST).unwrap().unwrap(), second_bytes);
            let mut quiet = indexer.consensus_subscriber();
            indexer.submit_block(loose.clone()).unwrap();
            assert!(quiet.try_recv().is_err(), "block upload does not broadcast");
            assert_eq!(
                indexer
                    .get_block(&hex_encode(digest_bytes(&loose.digest())))
                    .unwrap()
                    .unwrap(),
                loose_bytes
            );
        }

        let indexer = Indexer::new(schemes[0].clone(), Sequential)
            .with_database(&path, identity, "vrf", Some(0))
            .unwrap();
        assert_eq!(
            indexer.get_finalization(LATEST).unwrap().unwrap(),
            second_bytes
        );
        assert_eq!(indexer.get_block(LATEST).unwrap().unwrap(), second_bytes);
        assert_eq!(
            indexer
                .get_block(&hex_encode(&7u64.to_be_bytes()))
                .unwrap()
                .unwrap(),
            second_bytes
        );
        let mut restarted = indexer.consensus_subscriber();
        assert!(
            restarted.try_recv().is_err(),
            "a fresh websocket does not replay history"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    fn expect_open_err(result: Result<SqliteStore, SubmitError>) -> SubmitError {
        match result {
            Ok(_) => panic!("expected the database open to fail"),
            Err(err) => err,
        }
    }

    #[test]
    fn sqlite_open_refuses_a_different_database() {
        let dir = scratch("meta");
        let path = dir.join("indexer.sqlite");
        SqliteStore::open(&path, "id-a", "standard", Some(0)).unwrap();
        let mismatch = expect_open_err(SqliteStore::open(&path, "id-b", "standard", Some(0)));
        assert!(
            matches!(mismatch, SubmitError::Store(ref message) if message.contains("refusing to open")),
            "{mismatch}"
        );
        let mode = expect_open_err(SqliteStore::open(&path, "id-a", "vrf", Some(0)));
        assert!(
            matches!(mode, SubmitError::Store(ref message) if message.contains("certificate_mode"))
        );
        let size = expect_open_err(SqliteStore::open(&path, "id-a", "standard", None));
        assert!(matches!(size, SubmitError::Store(ref message) if message.contains("block_size")));

        {
            let conn = rusqlite::Connection::open(&path).unwrap();
            conn.execute("UPDATE meta SET value='other' WHERE key='alto_commit'", [])
                .unwrap();
        }
        let commit = expect_open_err(SqliteStore::open(&path, "id-a", "standard", Some(0)));
        assert!(
            matches!(commit, SubmitError::Store(ref message) if message.contains("alto_commit"))
        );

        let missing = dir.join("no-such-dir").join("indexer.sqlite");
        let parent = expect_open_err(SqliteStore::open(&missing, "id-a", "standard", None));
        assert!(
            matches!(parent, SubmitError::Store(ref message) if message.contains("does not exist"))
        );
        let view = SqliteStore::open(&dir.join("fresh.sqlite"), "id-a", "standard", None).unwrap();
        let overflow = view.insert_seed(u64::MAX, b"nope").unwrap_err();
        assert!(matches!(overflow, SubmitError::Store(_)));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn sqlite_store_failure_is_http_500() {
        let (schemes, _) = fixture(7);
        let dir = scratch("http500");
        let path = dir.join("indexer.sqlite");
        let indexer = Arc::new(
            Indexer::new(schemes[0].clone(), Sequential)
                .with_database(&path, "id-a", "vrf", None)
                .unwrap(),
        );
        let app = Api::new(indexer).router();
        let seed = seed_at(&schemes, u64::MAX);
        let response = app
            .oneshot(
                axum::http::Request::builder()
                    .method("POST")
                    .uri("/seed")
                    .body(axum::body::Body::from(seed.encode()))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::INTERNAL_SERVER_ERROR);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
