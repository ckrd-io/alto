@phase4 @pending
Feature: Phase 4 executable docs and comment policy enforcement in alto (dev branch)

  Background:
    Given the ckrd-io/alto repository on the dev integration branch

  Rule: Root AGENTS.md declares upstream-preserve comment policy and Gherkin runner

    Scenario: alto root AGENTS.md declares upstream-preserve, non-empty gherkin-runner, and bats
      When AGENTS.md is read at the repository root
      Then it contains a "comments: upstream-preserve" declaration line
      And it contains exactly one "gherkin-runner:" line with a non-empty command or "opt-out (<reason>)"
      And it contains a "shell-runner: bats" declaration line

    Scenario: alto gate fails closed when root AGENTS.md is missing
      Given a working tree with root AGENTS.md removed
      When the Phase 4 gate script runs on that tree
      Then it exits non-zero

    Scenario: alto gate fails closed when root AGENTS.md omits comments or gherkin-runner
      Given a working tree whose root AGENTS.md omits the "comments:" or "gherkin-runner:" line
      When the Phase 4 gate script runs on that tree
      Then it exits non-zero

  Rule: The declared Gherkin runner executes every owned dev feature and fails closed on vacuous green

    Scenario: alto gherkin-runner executes every owned feature under features/
      When the command declared by gherkin-runner runs
      Then it exits 0
      And every .feature file under features/ has at least one executed scenario
      And it reports executed scenarios greater than 0 and executed steps greater than 0

    Scenario: alto gherkin-runner fails on an empty feature file with no scenarios
      Given a feature file containing only a Feature header and no scenarios or steps
      When the declared gherkin-runner executes that feature
      Then it exits non-zero

    Scenario: alto gherkin-runner fails on a pending step
      Given a feature file whose scenario invokes a pending step
      When the declared gherkin-runner executes that feature
      Then it exits non-zero

    Scenario: alto gherkin-runner fails on an undefined step
      Given a feature file whose scenario invokes an undefined step
      When the declared gherkin-runner executes that feature
      Then it exits non-zero

    Scenario: alto gherkin-runner fails on a skipped step
      Given a feature file whose scenario invokes a skipped step
      When the declared gherkin-runner executes that feature
      Then it exits non-zero

  Rule: Ratcheted no-comments lint guards owned additions on dev without stripping upstream comments

    Scenario: alto no-comments lint passes on unchanged dev branch
      When the no-comments lint runs against origin/dev
      Then it exits 0

    Scenario: alto no-comments lint rejects a new explanatory comment in owned shell or bats additions
      Given a branch adding a "# explanatory comment" line to an owned file under scripts/ or tests/bats/
      When the no-comments lint runs against origin/dev
      Then it exits non-zero

    Scenario: alto no-comments lint permits shebangs and shellcheck directives in owned additions
      Given a branch adding a "#!/usr/bin/env bash" line on line 1 and a "# shellcheck disable=SC2034" pragma under scripts/
      When the no-comments lint runs against origin/dev
      Then it exits 0

    Scenario: alto no-comments lint preserves existing comments in upstream Rust trees
      Given a branch whose diff touches an upstream file under chain/ or validator/ without stripping its existing "//" comments
      When the no-comments lint runs against origin/dev
      Then it exits 0
      And existing "//" comments in chain/ and validator/ remain intact

    Scenario: alto no-comments lint fails closed on a missing base ref
      Given a base ref that does not exist
      When the no-comments lint runs against that base ref
      Then it exits non-zero
      And stderr names the missing base ref

  Rule: Phase 4 gate passes on dev without requiring rendered Markdown for this upstream fork

    Scenario: alto Phase 4 gate exits 0 on dev with no rendered Markdown files
      Given no rendered Markdown files exist beside features/*.feature
      When the Phase 4 gate script runs on the dev tree
      Then the Phase 4 gate script exits 0
      And it ran the declared gherkin-runner and the no-comments lint
