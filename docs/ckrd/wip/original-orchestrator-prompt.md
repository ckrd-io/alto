# Temporary WIP: Original Orchestrator Prompt

This file stores the exact prompt that started the container-test program implementation session. It is a temporary work-in-progress artifact and should be deleted once the program is fully verified and the source-of-truth rules are encoded solely in features/ and tests/bats/.

---

You are the orchestrator for one implementation of the Alto container-test program on branch `dev` of ckrd-io/alto (https://github.com/ckrd-io/alto). HEAD already contains docs/ckrd/container-test-program.md at fc7f921 or later. Implement the whole program. Do not stop between slices. Do not terraform apply to real AWS. Do not packer build. Do not push main. Do not force-push. Do not commit target/, cache/, keys, *.tfstate, or .terraform/.

The specs and the tests are the source of truth. Prose that restates behavior is deleted only after a Scenario or an assertion encodes that same fact. If it is not encoded, add the assertion first, then delete the sentence. Never delete a fact that exists only in a document.

## Orchestrator rules

You are the only agent that merges or pushes. Workers do not push. Each worker gets its own git worktree and its own branch agent/<id>, cut from the SHA you name. A worker that edits a path outside its write set is discarded and rerun. You never hand-merge one file that two workers both changed. You merge in the order below, and you abort the merge on any overlap.

Order, and it is the only order:

1. Worker A on `dev`. Merge agent/a into `dev`.
2. Cut agent/b and agent/c from that new `dev`. Run B and C in parallel. Merge B, then C. Their write sets are disjoint. A conflict means you picked the sets wrong. Discard and rerun. Do not resolve it by editing both sides.
3. Cut agent/d from that `dev`. Merge D.
4. Cut agent/e from that `dev`. Merge E.
5. You alone run the definition-of-done commands. You alone push `dev`.

Give every worker the hard rules and only its own write set. Do not give a worker another worker's files to "tidy".

## Hard rules for every worker

- Repo: ckrd-io/alto. Branch base: `dev`. Pin 5988e174cee3f675146f251f9ddac1a2970bbfba. Do not retarget main.
- Do not import, subrepo, or copy 0mm-mark/paperclip-dev, ckrd-mesh, or ckrd-vps. Do not add bin/_run. Do not copy paperclip tests, conventions.bats, or # Maps: comments.
- Do not add a submodule. git subrepo only, and only Worker A creates tools/0mm-containers.
- Do not edit files under tools/0mm-containers except by git subrepo. Do not patch bin/0mm-run in this tree. Do not open an upstream issue unless a manifest truly cannot express an Alto CLI. That case is not expected. Skip it. Do not block the program on it.
- bats comes from tools/0mm-containers/bin/install-dev-tools with BTSTRP_ROOT set to a tmp dir. Do not apt-get install bats. Do not commit that cache.
- Do not add behave, cucumber, or shellspec. Do not add a second assertion of the same fact.
- Red, then green, in the same worker: the new test fails for the real reason, then the implementation makes that test pass. A script that always exits 1 is forbidden. A skip that turns the suite green is forbidden. Missing podman, qemu, or LocalStack must fail the test and name the missing command.
- Generate output and keys stay in a tmp dir, mode 0700, removed on exit. Never commit them.
- An @test title that covers a Scenario is exactly that Scenario title. Nothing else.
- You do not edit AGENT.md, docs/, or another worker's write set.

## Write sets

Worker A, tools and script contracts. Write only:

- tools/0mm-containers/ (git subrepo clone of https://github.com/0MM-Network/0mm-containers.git, branch master, method merge)
- .gitignore (only cache and subrepo scratch that the clone does not already ignore)
- features/scripts.feature
- tests/bats/scripts.bats

Scenarios, these titles, no others:

- generate refuses an output path inside the repo
- phase3-check never applies terraform
- graviton2 targets neoverse-n1

The bats file calls scripts/devnet-generate.sh, scripts/phase3-check.sh, and scripts/graviton2.sh. It does not rewrite them. Assert: an in-repo output path is refused; phase3-check.sh contains no terraform apply; graviton2.sh sets neoverse-n1 and does not set neoverse-512tvb. Also assert tools/0mm-containers/.gitrepo has method = merge, the repo has no .gitmodules, and bin/_run does not exist. Read scripts. Do not modify them.

Worker B, devnet. Write only:

- features/devnet.feature
- tests/bats/devnet.bats
- tests/bdd/ (delete only after the bats below encodes the same behavior)
- explorer build output is gitignored. You may build it. Do not commit explorer/build, node_modules, or target/.

Move the existing scenario out of tests/bdd/features/devnet.feature. One scenario, title exactly:

- finalized bytes survive SIGKILL

Steps that must be the assertions, not comments: local deploy generate, 4 peers, 1 bootstrapper, stable leader, sqlite indexer, database outside the repo; four validator containers and one indexer container on a private network, not the host network, not one shared container; publish only indexer 8080; GET /health is 200; GET / is 200; GET /finalization/latest bytes are unchanged after SIGKILL of the indexer container and a restart on the same sqlite file; a new websocket receives no pre-kill frame. Binaries are the existing neoverse-n1 aarch64 ELFs. Do not rebuild them as host-arch to pass. qemu is allowed. GET / stays a real assertion: build the explorer and relink the indexer, do not weaken the assert. Delete tests/bdd/docker-compose.yml, tests/bdd/run.sh, tests/bdd/devnet.sh, and tests/bdd/features/ when, and only when, tests/bats/devnet.bats is that scenario. Do not call 0mm-run for this harness. Do not use --network host.

Worker C, LocalStack. Write only:

- features/localstack.feature
- tests/bats/localstack.bats
- tests/terraform/localstack.sh (delete it in this worker once the bats is the real apply)

One scenario, title exactly:

- localstack apply creates four VPCs and six peerings

Apply infra/envs/dev to LocalStack, assert four VPCs and six peering connections, destroy, leave no state behind. State and the LocalStack data dir are tmp. Do not use the real backend ckrd-alto-tfstate. Do not apply to a real AWS account. Delete tests/terraform/localstack.sh only inside this worker, and only after the bats would fail on a missing VPC rather than on an unconditional exit 1. You may edit infra/ only if this test cannot pass without a plan bug. If you need an infra edit, stop and return the file list to the orchestrator before writing it. Do not touch infra if the plan is already what the test needs.

Worker D, the fast entrypoint. Write only:

- scripts/test-fast.sh
- scripts/phase3-check.sh
- githooks/pre-commit
- tools/install-githooks.sh

test-fast.sh runs tests/bats/scripts.bats and terraform test in infra/bootstrap and infra/envs/dev (init -backend=false). It does not run devnet.bats or localstack.bats. It does not apt-get bats. It uses bats from a tmp BTSTRP_ROOT. phase3-check.sh calls test-fast.sh and does not grow a terraform apply. The pre-commit hook runs test-fast.sh only, and unsets GIT_DIR and GIT_INDEX_FILE before any nested git. Do not put the devnet or LocalStack bats on the hook.

Worker E, source of truth. Write only:

- tests/bats/spec_is_source.bats
- AGENT.md
- infra/AGENT.md
- packer/AGENT.md
- scripts/AGENT.md
- tests/AGENT.md
- docs/ckrd/**

spec_is_source.bats fails if any of these is false:

- Every Scenario title under features/ has exactly one @test of that title under tests/bats/.
- Every @test under tests/bats/ whose title is one of the five scenario titles above is that one match.
- No file under docs/ or named AGENT.md contains a behavioral sentence that is not already an assertion in features/, tests/bats/, tests/**/*.tftest.hcl, or indexer/src/lib.rs.
- tools/0mm-containers is a subrepo, .gitmodules is absent, bin/_run is absent.

A behavioral sentence is any claim about what the system does, what a command refuses, what a port or a CIDR is, what a test gate is, or what an upstream tool forbids. A pin, a "do not restate behavior in this file" pointer, and a path to the feature file are not behavioral and may stay, in five lines or fewer per AGENT.md.

Before you delete a paragraph, point at the assertion that already encodes it. If you cannot, add the missing assertion to tests/bats/spec_is_source.bats or to the feature that owns that fact. Do not add it to another worker's bats file. Then delete the paragraph. docs/ckrd/sqlite-persistence.md and phase-1-inspection.md lose only sentences that indexer tests or the features already assert. docs/ckrd/container-test-program.md is deleted in this worker after spec_is_source.bats encodes its surviving rules (subrepo not submodule, no paperclip import, no bin/_run, no host-network devnet, no always-exit-1 stub, Phase 4 still forbidden). Do not leave a second copy of the program in AGENT.md.

## Definition of done

You run these yourself after E is merged. All must be true. Then push `dev`.

- git status is clean. git branch --show-current is dev. No .gitmodules. No bin/_run. tools/0mm-containers/.gitrepo exists and says method = merge.
- tests/bats/scripts.bats and tests/bats/spec_is_source.bats pass, using bats from install-dev-tools in a tmp BTSTRP_ROOT.
- terraform test is green in infra/bootstrap and infra/envs/dev.
- tests/bats/devnet.bats and tests/bats/localstack.bats exist, their titles match the features, and they are not unconditional exits. If an engine is missing they fail by naming it. If the engine exists they pass for the real assertions, including GET / 200 and the peering count.
- tests/bdd/docker-compose.yml, tests/bdd/run.sh, and tests/terraform/localstack.sh are gone.
- No AGENT.md and no file in docs/ckrd restates a rule that a test already asserts. container-test-program.md is gone.
- The diff against the start of this run contains no file from paperclip-dev, no committed key, and no committed ELF.
- Report the five scenario titles, the commit SHAs on dev, and for devnet and localstack whether the run was green or a named missing-engine failure. Do not call a missing-engine failure a pass.
