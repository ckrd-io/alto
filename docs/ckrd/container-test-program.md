# Container test program

Date: 2026-12-16. Source reviewed: [0mm-mark/paperclip-dev](https://github.com/0mm-mark/paperclip-dev) `main` (layout in `REPO_LAYOUT.md`, shims in `bin/`, acceptance in `tests/bats`, `tests/shellspec`, `features/`, container contract in the vendored `0mm-containers/docs/adr/0001-container-contract-testing.md`). This file is the program. It does not apply AWS, publish an AMI, or vendor an upstream tree.

Phase 4 stays closed until the devnet scenario and the LocalStack scenario are actually green. `terraform test` with `mock_provider` is not one of those scenarios.

## What was evaluated

paperclip-dev runs project tools through `bin/` shims. `bin/_run` is rootless Podman: same-path mounts for the repo, cwd, and `TMPDIR`, caller env forwarded, `--userns keep-id`, `--network host`, and a watcher that `podman rm -f` the container if the shim dies. `bin/python` and `bin/shellcheck` are that shim. `bin/bats` and `bin/shellspec` are symlinks into gitignored `cache/`, filled by `0mm-containers/bin/install-dev-tools`. `bin/git-subrepo` execs `cache/git-subrepo` and exits if the cache is missing.

Upstream trees are git subrepos, not submodules. `0mm-containers/.gitrepo`, `ckrd-mesh/.gitrepo`, and `ckrd-vps/.gitrepo` record remote, branch, commit, parent, `method = merge`. `ckrd-mesh` and `ckrd-vps` each carry another `0mm-containers`.

Gherkin under `features/` is the spec. bats and shellspec are the executable layer. There is no cucumber, behave, or godog config. A test counts as covering a scenario only when the file has `# Maps:` and the test has `# Scenario: <exact title>`, and (after their T3) no surviving bash mutant. Their 2026-10-29 research measured that: 54 of 127 `.feature` files are the same `0mm-containers` tree three times; of the unique scenarios, about 19% matched a test title. Lock 1 of `docs/grills/2026-10-29-gherkin-acceptance-layer.md` parks a real runner until a later e2e slice. `ckrd-vps/docs/testing.md` says "no cucumber runtime".

`0mm-containers` ADR 0001 splits image work into shim smoke (bash) and in-guest contract (Node Testcontainers on the rootless Podman socket, Goss 0.4.9 executed inside the guest, never baked into the image). `0mm-containers/terraform/TESTING.md` contradicts that: it says `git clone bats-core` and `sudo ./install.sh /usr/local`, or `apt-get install bats`.

`scripts/test-all.sh` sets `PATH` to the repo shims plus `/usr/bin:/bin` and fails if `bats`, `shellspec`, `terraform` (`tofu`), `packer`, or `aws` resolve outside the tree. `githooks/pre-commit` runs that full suite. They measured 81s warm and 90s cold, and slice F7 says that cost is unpaid design work. `features/tooling-local-ci-runner.feature` says that inside the CI container, `./bin/bats` must not call Podman at all.

## Verdict

Copy the discipline. Do not copy the tree.

| Keep | Refuse |
|---|---|
| Fail closed. Missing engine, image, or cache is exit non-zero, with the next command named. `bin/npx` exits 2 rather than quietly calling a host tool. | Importing paperclip-dev, ckrd-mesh, or ckrd-vps. Each nests a full `0mm-containers`, including the opencode/gsd artifact tree. |
| `bin/_run` for CLI tools: same-path mounts, env forward, `keep-id`, orphan reaper. | `--network host` for the four-validator harness. paperclip uses it so a CLI sees host ports. Alto's current `tests/bdd/docker-compose.yml` also uses host networking, inside one `ubuntu:24.04` container. That cannot show peering, and a SIGKILL there is a process kill in a shared netns, not a node kill. |
| git subrepo when an upstream git tree is incorporated. Submodules stay banned. `.gitrepo` is the pin. | Subrepo of `0MM-Network/0mm-containers` into this fork. The blob is the wrong product (agent images, a systemd-in-systemd terraform lab, an ecs-api example). `terraform/TESTING.md` is a host-install path this program forbids. |
| bats for script contracts. shellspec for pure bash functions. Do not assert the same fact in both. | Directory-name conventions. `tests/bats/conventions.bats` required the checkout to be named `paperclip-dev` (their F1). Derive the root with `git rev-parse --show-toplevel`. |
| Goss only inside a guest, never in the AMI or the indexer image. Secrets and generate output stay on a tmp dir outside the repo. | Treating `# Maps:` comments as the acceptance test. Their own count was 19% title match, and lock 1 left the `.feature` files unexecuted. This repo's gate is HTTP bytes after SIGKILL. A comment cannot fail that. |
| Fast suite vs slow suite. | A pre-commit hook that runs cargo, qemu, or compose. Their F7 already shows a full suite on every commit is the wrong default. |
| One image, role selected outside it. paperclip has one Paperclip image; this repo already has one Packer AMI. | The `0mm-containers/terraform` Containerfile (rootful systemd, nested Podman, LocalStack as a login service). LocalStack for Alto is the pinned official image, started by the scenario, torn down by the scenario. |

`tests/terraform/localstack.sh` is not a red test. It exits 1 even when Docker exists. A red test names a behavior that an implementation can turn green. That script cannot.

## Alto constraints the program does not relax

- Branch `dev` only. Pin `5988e174cee3f675146f251f9ddac1a2970bbfba`. No live `terraform apply`, no `packer build`, until the two gates below are green.
- `deploy generate` remains the key path. Generated YAML stays out of the repo (`scripts/devnet-generate.sh` already refuses an in-repo output).
- Validator and indexer under test are the `neoverse-n1` ELFs, machine 183. An x86 host runs them only with qemu user-static. Do not switch the scenario to host-arch binaries to make it pass.
- P2P stays on a private network. The scenario publishes indexer `:8080` and nothing else to the host.
- Thread numbers and retention stay a hypothesis until measured. This program does not retune them.

## Three runners, three jobs

| Runner | Executes | Does not execute |
|---|---|---|
| Gherkin, via behave in a test image | Outside behavior: generate, start, `GET /health`, `GET /`, `GET /finalization/latest`, SIGKILL, same bytes, websocket has no pre-kill frame. LocalStack apply of the dev plans. | Bash unit assertions. Terraform plan math (that stays `.tftest.hcl`). |
| bats | Script contracts: `devnet-generate.sh` refuses the repo root, `phase3-check.sh` does not apply, shims fail closed, `PATH` does not escape `bin/`. | The consensus scenario. |
| shellspec | Pure functions once a `lib/` exists (image name, port, CIDR constants). | Process lifecycle. |

behave is the runner paperclip's own research ranked first for a bash-plus-HTTP boundary, and it is the one that makes `.feature` files executable. It lives in `oci/test`, not in `Cargo.toml`. cucumber-rs would add a crate next to the consensus pin. Shellkin cannot represent tags. cucumber-js would revive a Node toolchain this repo does not have. shellspec is not a Gherkin runner (its author says so; paperclip recorded that).

Do not duplicate a scenario as a bats `@test` and a shellspec `It`. The feature is the scenario. bats may assert that `bin/behave` is the thing that runs it.

## Incorporation

| Upstream | How | Path |
|---|---|---|
| bats-core | `git subrepo` | `tools/bats-core` |
| shellspec | `git subrepo` | `tools/shellspec` |
| git-subrepo | `git subrepo` | `tools/git-subrepo` |
| behave | pip pin in `oci/test/Containerfile` | not a git tree |
| commonware alto | already this fork | repo root. Do not wrap it in a subrepo |
| paperclip-dev, 0mm-containers, ckrd-mesh, ckrd-vps | not incorporated | — |

First fetch of git-subrepo itself is a clone, then immediately `git subrepo` so the pin is `.gitrepo` and not an untracked checkout. No `.gitmodules`. `bin/bats` execs `tools/bats-core/bin/bats`. `bin/shellspec` execs `tools/shellspec/shellspec`. They are not copied into `cache/` and they are not installed under `/usr/local`.

`bin/git-subrepo` fails closed with the init command when `tools/git-subrepo/lib/git-subrepo` is absent. Push and pull of a subrepo happen only on `dev`.

## Engine

Podman is the engine, rootless on Mark's hosts. `bin/_run` accepts `podman` or, only if `ALTO_ENGINE=docker` is set, Docker. Default is podman. The shim does not fall through to a host binary.

Two networks:

- CLI shims (`terraform`, `packer`, `shellcheck`, `behave`) use `bin/_run` with the orphan reaper. They may use host networking so `terraform test` can reach nothing it does not already reach; they do not mount a cloud credential directory.
- The devnet uses a Podman network `alto-devnet`. Four validator containers and one indexer container. No host network. Ports: indexer 8080 published; P2P 4545 only on `alto-devnet`. Generate dir and sqlite dir are tmp dirs, mode 0700, removed on exit.

`bin/terraform` and `bin/packer` are shims onto pinned images (`hashicorp/terraform:1.11.4`, `hashicorp/packer:1.11.2`, both already the versions that passed Phase 3). A hermetic check fails if `command -v terraform` is `/usr/local/bin/terraform`. Until those shims exist, that check is red on purpose. The Rust toolchain stays a host exception, named in the check's allowlist (`cargo`, `rustc`, `zig`). It is not shimmed in this program.

## Suites

| Script | Contents | When |
|---|---|---|
| `scripts/test-fast.sh` | bats, shellspec, `terraform test` (both roots), `packer validate` | pre-commit, and every push |
| `scripts/test-devnet.sh` | `bin/behave features/` persistence scenario | before Phase 4, not on every commit |
| `scripts/test-localstack.sh` | `bin/behave features/localstack.feature` | before Phase 4, not on every commit |

`scripts/phase3-check.sh` becomes a caller of `test-fast.sh` plus a pointer at the two slow suites. It must not print "stay red" and exit 0 once those suites exist. Absence of an engine fails `test-devnet.sh` and `test-localstack.sh`. It does not fail `test-fast.sh`.

`githooks/pre-commit` runs `test-fast.sh` only. Unset `GIT_DIR` and `GIT_INDEX_FILE` before any nested git (paperclip learned this the hard way in `githooks/pre-commit`).

## Slices

Each slice lands a failing executable check first, then the implementation that turns that check green. Stop after the slice and show the red log and the green log. Do not start the next slice in the same push.

| Slice | Red first | Green when | Out |
|---|---|---|---|
| S0 | This document. | Reviewer accepts the refusals above. | No shims, no subrepo, no Podman. |
| S1 | `features/devnet.feature` is the moved scenario from `tests/bdd/features/devnet.feature`. `bin/behave` is absent. `tests/bats/behave.bats` runs `bin/behave features/devnet.feature` and fails because the shim is missing. | `bin/behave` exists, the image builds, unimplemented steps fail the feature with the missing step names, not with "command not found". The old `tests/bdd/run.sh` path is still the Phase 3 stub and is not deleted in S1. | No validators started. |
| S2 | `tests/bats/subrepo.bats` asserts `tools/bats-core/.gitrepo` and `tools/shellspec/.gitrepo` exist, `method = merge`, and no `.gitmodules`. Fails. | Those two subrepos are on `dev`. `bin/bats` and `bin/shellspec` exec them. `git submodule status` is empty. | No 0mm-containers. |
| S3 | `tests/bats/shims.bats`: `bin/terraform version` equals 1.11.4 and its path is under `bin/`; same for packer 1.11.2; `bin/_run` with a missing engine exits non-zero and names the engine. | Shims and the orphan reaper. `scripts/test-fast.sh` runs bats, the existing `terraform test`, and `packer validate` through the shims. | No apply. Rustc still host. |
| S4 | `features/devnet.feature` steps are implemented and fail on a missing `alto-devnet` network, or on `GET /finalization/latest` after SIGKILL. `tests/bdd/docker-compose.yml` is not the runner. | Four validator containers and one indexer on `alto-devnet`, official generate in a tmp dir, sqlite on a volume, SIGKILL of the indexer container, same finalization bytes, new websocket has no pre-kill frame, `GET /` is 200 (explorer embedded and indexer rebuilt). | No AWS. |
| S5 | `features/localstack.feature`: `terraform apply` of `infra/envs/dev` against LocalStack creates the four VPCs and the six peerings, then destroys them. Replaces `tests/terraform/localstack.sh`. The new scenario fails closed if LocalStack is down. It must be possible to make it pass. | Apply and destroy are green against the pinned LocalStack image. State stays in the scenario tmp dir, not `ckrd-alto-tfstate`. | No real AWS account. |
| S6 | Optional, after S4. `goss.yaml` for the node image: both binaries, `alto-boot`, unit files, datasource uid `PBFA97CFB590B2093`. Fails because Goss is not in the guest and not in the image. | Goss runs via `podman exec` from the test, binary mounted from `tools/`, not apt, not a Packer provisioner. | No AMI publish. |

S4 is the compose gate. S5 is the LocalStack gate. Phase 4 does not start with either red.

## Explorer

S4 cannot go green while `GET /` is 404. `indexer/build.rs` embeds `explorer/build`, which is gitignored and empty. Before the SIGKILL assertion is meaningful, `npm run build:react` (or the full explorer build) must fill `explorer/build` and `PACKAGE=alto-indexer` must relink. That relink is part of S4's green, not a side quest after it.

## Non-goals

- Bash mutation testing. paperclip's T3 is real and it is not on the path to `dev.ckrd.io`.
- A self-hosted GitHub Actions runner. Their local-runner feature is an asioai concern.
- Retuning `blocking-threads`, the storage pool, or retention.
- Copying Grafana, Prometheus, or the AMI into the S4 network. Monitoring joins a later scenario once S4 is green.
- Editing `main`.
