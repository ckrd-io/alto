# Container test program

Date: 2026-12-16, revised the same day. paperclip-dev was read so this repo can adopt what fits. It is not imported, not subrepo'd, and not a source of tests.

Phase 4 stays closed until Alto's own devnet scenario and LocalStack scenario are green. `terraform test` with `mock_provider` is not one of those scenarios.

## What paperclip-dev shows

[0mm-mark/paperclip-dev](https://github.com/0mm-mark/paperclip-dev) `main` is a host of thin shims. `bin/_run` is rootless Podman with same-path mounts, the caller's environment, `--network host`, and a watcher that removes the container if the shim is killed. `bin/bats` and `bin/shellspec` are links into a gitignored `cache/` filled by `0mm-containers/bin/install-dev-tools`. Upstream trees are git subrepos (`method = merge` in `.gitrepo`). There are three copies of `0mm-containers`: at the root, under `ckrd-mesh/`, and under `ckrd-vps/`.

Its `.feature` files are not executed. Lock 1 of `docs/grills/2026-10-29-gherkin-acceptance-layer.md` parks behave and cucumber. A scenario counts only through a `# Maps:` / `# Scenario:` comment. Their 2026-10-29 count was about 19% of unique scenarios matching a test title. `tests/bats/conventions.bats` and `tests/shellspec/spec/conventions_spec.sh` assert the same slug, image, and port, and the bats file required the checkout directory to be named `paperclip-dev`. `githooks/pre-commit` runs the whole suite (they measured 81s warm). `0mm-containers/terraform/TESTING.md` still says to `sudo` or `apt-get install bats`.

`bin/_run` is the older, looser shape. The shared dispatcher already lives in [0MM-Network/0mm-containers](https://github.com/0MM-Network/0mm-containers) as `bin/0mm-run` (ADR 0002, still marked Proposed). It refuses privileged, extra caps, host network, and arbitrary volume flags. Images are `name@sha256:<64 hex>`. The podman floor is `--rm --userns=keep-id --cap-drop=all --security-opt=no-new-privileges --read-only`, network `none` unless the manifest says `pasta` or `slirp4netns`, and the only project mount is `$PWD:/work`. `test/unit/0mm_run_contract.bats` is that contract. It stays in that repo. This repo does not copy it.

## Rule

Adopt the idea. Write the test that this repo needs. Do not paste theirs.

| Adopt, rewritten here | Do not take |
|---|---|
| Fail closed, and name the next command. | paperclip-dev, ckrd-mesh, or ckrd-vps as a subrepo or a copy. |
| Red executable check, then the change that turns it green. | Their `.feature` files, `conventions.bats`, grok-bot tests, or `# Maps:` comments as a substitute for a failure. |
| git subrepo, never a submodule, when an upstream tree is incorporated. One copy. | A second subrepo of bats-core, shellspec, or git-subrepo. `install-dev-tools` already fetches those into `cache/` inside `0mm-containers`. |
| Fast suite separate from the devnet suite. | Their pre-commit running cargo, qemu, or the devnet. |
| Generate output and keys outside the repo. | `bin/_run`. `0mm-run` replaced it. Copying `_run` would fork the dispatcher. |
| Private network for the four validators. Publish indexer `:8080` only. | `tests/bdd/docker-compose.yml`'s one container on the host network. A SIGKILL there is not a node kill. |

## Sharing

Common container functionality belongs to `0MM-Network/0mm-containers` unless some other repo already owns it. The sequence is fixed:

1. Open an issue on that repo describing the missing behavior.
2. Implement it there, with that repo's tests.
3. In this repo, `git subrepo pull tools/0mm-containers` (the path is created on the first clone, and only then).

No issue is open. Nothing this repo needs is missing upstream yet:

- Tool bootstrap is `bin/install-dev-tools` (bats, shellspec, git-subrepo under `cache/`).
- A containerized CLI is a manifest passed to `bin/0mm-run`, not a new shim.
- The four-validator harness is not common. It knows Alto's generate flags, ports `3000`/`4545`/`8080`, the sqlite path, and a SIGKILL of one container. It stays in this repo. Do not ask `0mm-run` to grow a podman socket mount or `--network host` for it. ADR 0002 refuses both.

`tools/0mm-containers` is added in the slice that first runs `install-dev-tools` or `0mm-run`. Not before. Not nested. `terraform/TESTING.md`'s apt install is an upstream doc bug. File it only if a slice here actually follows that file. Do not "fix" it by copying the file into Alto.

`0mm-run` exits 2 when the caller is root or podman is rootful. That is upstream behavior. Do not patch it in this tree.

## Tests that belong here

| Test | Asserts | Runner |
|---|---|---|
| `features/devnet.feature` scenario "finalized bytes survive SIGKILL" | Local generate, 4 peers, 1 bootstrapper, stable leader, sqlite indexer, `GET /health` and `GET /` are 200, `GET /finalization/latest` bytes survive SIGKILL of the indexer container, a new websocket gets no pre-kill frame. | bats in this repo. The `@test` title is the scenario title. |
| `features/localstack.feature` | `terraform apply` of `infra/envs/dev` against LocalStack creates four VPCs and six peerings, then destroys them. State stays in the scenario tmp dir. | bats in this repo. |
| Script contracts | `scripts/devnet-generate.sh` refuses an in-repo output. `scripts/phase3-check.sh` has no `terraform apply`. `scripts/graviton2.sh` sets `neoverse-n1` and does not set `neoverse-512tvb`. | bats. |
| Plan tests already on `dev` | `infra/bootstrap/tests/oidc.tftest.hcl`, `infra/envs/dev/tests/topology.tftest.hcl`. | `terraform test`. |

shellspec is not added until this repo has a pure bash function worth isolating. It must not repeat a bats assertion. behave, cucumber-js, and cucumber-rs are not added. Two scenarios do not justify a new language, and a runner inside `0mm-run` cannot see the podman socket without an upstream contract change this program refuses.

`tests/terraform/localstack.sh` is not a red test. It exits 1 even when an engine exists, so it cannot turn green. The LocalStack bats replaces it. Until that bats exists, the script stays as a known stub.

## Constraints that do not move

- Branch `dev` only. Pin `5988e174cee3f675146f251f9ddac1a2970bbfba`. No live apply and no `packer build` until both scenarios are green.
- `deploy generate` stays the key path. YAML it writes is not committed.
- The binaries under test are the `neoverse-n1` ELFs (machine 183). An x86 host runs them with qemu. Do not swap in host-arch binaries to pass.
- Explorer `GET /` stays 404 until `explorer/build` is produced and the indexer is relinked. That relink is part of making the devnet scenario green, not a later cleanup.
- Thread counts and retention stay a hypothesis.

## Slices

Stop after each slice. Show the failing check, then the green check. Do not start the next slice in the same push.

| Slice | Red first | Green when |
|---|---|---|
| S0 | This revision. | Accepted. No subrepo and no new test in this push. |
| S1 | `git subrepo clone` of `0MM-Network/0mm-containers` into `tools/0mm-containers`. A bats file here, not upstream, fails because `scripts/devnet-generate.sh` is not yet invoked by a test that asserts an in-repo output is refused. | `.gitrepo` is present, `method = merge`, no `.gitmodules`. `tools/0mm-containers/bin/install-dev-tools` with `BTSTRP_ROOT` pointed at a tmp dir provides bats. The generate refusal test passes. No paperclip file is in the diff. |
| S2 | A bats `@test` whose title is `finalized bytes survive SIGKILL` fails on the real assertion (missing network, or finalization bytes differ). | Four validator containers and one indexer on a private network, official generate in a tmp dir, sqlite on a volume, SIGKILL of the indexer container, same bytes, websocket has no pre-kill frame, `GET /` is 200. `tests/bdd/docker-compose.yml` is not the runner. |
| S3 | A bats test applies `infra/envs/dev` to LocalStack and fails because the four VPCs are absent. | Apply then destroy is green. The always-exit-1 `localstack.sh` is deleted in this slice. |
| S4 | Only if a CLI must run through `0mm-run` and the manifest schema cannot say it. The issue is opened before any local edit to `bin/0mm-run`. | The upstream change is merged and `git subrepo pull tools/0mm-containers` is the only diff under that path. |

S2 and S3 are the Phase 4 gates. `scripts/test-fast.sh`, when it exists, runs the script-contract bats and the two `terraform test` roots. It does not run S2 or S3. A pre-commit hook, if added, runs `test-fast.sh` only.

## Non-goals

- Bash mutation testing.
- A self-hosted GitHub runner.
- Retuning pool sizes.
- Putting Grafana into the S2 network.
- Editing `main`.
