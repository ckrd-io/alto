@phase4 @pending
Feature: Phase 4 executable docs and comment policy enforcement in alto (dev branch)

  Background:
    Given the ckrd-io/alto repository on the dev integration branch

  Rule: Root AGENTS.md declares upstream-preserve comment policy and an executable Gherkin runner

    Scenario: alto root AGENTS.md declares upstream-preserve, an executable gherkin-runner command, and bats
      When AGENTS.md is read at the repository root
      Then it contains exactly one "comments: upstream-preserve" declaration line
      And it contains exactly one "gherkin-runner:" line
      And the value of that "gherkin-runner:" line is a non-empty command that can be executed
      And that value does not start with "opt-out"
      And it contains exactly one "shell-runner: bats" declaration line

    Scenario: alto gate fails closed when root AGENTS.md is missing
      Given a working tree with root AGENTS.md removed
      When the Phase 4 gate script runs on that tree
      Then it exits non-zero
      And stderr contains "AGENTS.md"

    Scenario: alto gate fails closed when root AGENTS.md omits the comments line
      Given a working tree whose root AGENTS.md omits the "comments:" line and keeps the "gherkin-runner:" and "shell-runner:" lines
      When the Phase 4 gate script runs on that tree
      Then it exits non-zero
      And stderr contains "comments:"

    Scenario: alto gate fails closed when root AGENTS.md omits the gherkin-runner line
      Given a working tree whose root AGENTS.md omits the "gherkin-runner:" line and keeps the "comments:" and "shell-runner:" lines
      When the Phase 4 gate script runs on that tree
      Then it exits non-zero
      And stderr contains "gherkin-runner:"

    Scenario: alto gate fails closed when root AGENTS.md omits the shell-runner line
      Given a working tree whose root AGENTS.md omits the "shell-runner:" line and keeps the "comments:" and "gherkin-runner:" lines
      When the Phase 4 gate script runs on that tree
      Then it exits non-zero
      And stderr contains "shell-runner:"

  Rule: The declared Gherkin runner executes every owned dev feature and fails closed on vacuous green

    Scenario: alto gherkin-runner executes every owned feature under features/
      When the command declared by gherkin-runner runs
      Then it exits 0
      And every .feature file under features/ has at least one executed scenario
      And it reports executed scenarios greater than 0 and executed steps greater than 0

    Scenario: alto gherkin-runner fails on a feature file that contains only a Feature header
      Given a feature file containing only a Feature header and no scenarios or steps
      When the declared gherkin-runner executes that feature
      Then it exits non-zero

    Scenario: alto gherkin-runner fails on a scenario that has no steps
      Given a feature file whose only scenario has no Given, When, Then, And, or But steps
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

    Scenario: alto no-comments lint rejects a new explanatory comment in an owned scripts addition
      Given a branch adding a "# explanatory comment" line to an owned file under scripts/
      When the no-comments lint runs against origin/dev
      Then it exits non-zero

    Scenario: alto no-comments lint rejects a new explanatory comment in an owned tests/bats addition
      Given a branch adding a "# explanatory comment" line to an owned file under tests/bats/
      When the no-comments lint runs against origin/dev
      Then it exits non-zero

    Scenario: alto no-comments lint permits a shebang on line 1 of an owned scripts addition
      Given a branch adding a "#!/usr/bin/env bash" line on line 1 of a new owned file under scripts/
      When the no-comments lint runs against origin/dev
      Then it exits 0

    Scenario: alto no-comments lint permits a shellcheck directive in an owned scripts addition
      Given a branch adding a "# shellcheck disable=SC2034" line to an owned file under scripts/
      When the no-comments lint runs against origin/dev
      Then it exits 0

    Scenario: alto no-comments lint ignores a comment that already exists on origin/dev when the diff adds only code
      Given a branch that adds a code line to an owned file under scripts/ and leaves that file's existing "#" comments unchanged
      When the no-comments lint runs against origin/dev
      Then it exits 0

    Scenario: alto no-comments lint preserves existing comments in an upstream chain file
      Given a branch that adds a code line to a file under chain/ and leaves that file's existing "//" comments unchanged
      When the no-comments lint runs against origin/dev
      Then it exits 0
      And the existing "//" comments in that chain/ file are byte-identical to origin/dev

    Scenario: alto no-comments lint preserves existing comments in an upstream validator file
      Given a branch that adds a code line to a file under validator/ and leaves that file's existing "//" comments unchanged
      When the no-comments lint runs against origin/dev
      Then it exits 0
      And the existing "//" comments in that validator/ file are byte-identical to origin/dev

    Scenario: alto no-comments lint fails closed on a missing base ref
      Given a base ref that does not exist
      When the no-comments lint runs against that base ref
      Then it exits non-zero
      And stderr names the missing base ref

  Rule: Phase 4 gate passes on dev without requiring rendered Markdown, and fails when either gate fails

    Scenario: alto Phase 4 gate exits 0 on dev with no rendered Markdown files
      Given no rendered Markdown files exist beside features/*.feature
      When the Phase 4 gate script runs on the dev tree
      Then the Phase 4 gate script exits 0
      And it ran the declared gherkin-runner and the no-comments lint

    Scenario: alto Phase 4 gate exits non-zero when the declared gherkin-runner fails
      Given the declared gherkin-runner exits non-zero and the no-comments lint exits 0
      When the Phase 4 gate script runs
      Then the Phase 4 gate script exits non-zero

    Scenario: alto Phase 4 gate exits non-zero when the no-comments lint fails
      Given the no-comments lint exits non-zero and the declared gherkin-runner exits 0
      When the Phase 4 gate script runs
      Then the Phase 4 gate script exits non-zero
