@phase4 @pending
Feature: Phase 4 executable docs and comment policy enforcement in alto (dev branch)

  Background:
    Given the ckrd-io/alto repository on the dev integration branch

  Rule: Root AGENTS.md declares upstream-preserve comment policy and Gherkin runner

    Scenario: alto root AGENTS.md declares upstream-preserve and one gherkin-runner
      When AGENTS.md is read at the repository root
      Then it contains "comments: upstream-preserve"
      And it contains exactly one "gherkin-runner:" declaration
      And it contains "shell-runner: bats"

  Rule: The declared Gherkin runner executes owned dev features and fails closed on vacuous green

    Scenario: alto gherkin-runner executes owned features and reports non-zero steps
      When the command declared by gherkin-runner runs
      Then it exits 0
      And it reports executed scenarios and steps greater than 0

    Scenario: alto gherkin-runner fails on zero executed steps, pending, undefined, or skipped
      Given a feature with zero executed steps or a pending, undefined, or skipped step
      When the declared gherkin-runner executes that feature
      Then it exits non-zero

  Rule: Ratcheted no-comments lint guards owned additions on dev without stripping upstream comments

    Scenario: alto no-comments lint passes on unchanged dev branch
      When the no-comments lint runs against origin/dev
      Then it exits 0

    Scenario: alto no-comments lint rejects new explanatory comments in owned additions on dev
      Given a branch adding an explanatory comment line to an owned file on dev
      When the no-comments lint runs against origin/dev
      Then it exits non-zero

    Scenario: alto no-comments lint preserves upstream comments on main and untouched upstream code
      Given untouched upstream files containing comments
      When the no-comments lint runs against origin/dev
      Then upstream comments are not flagged or stripped

    Scenario: alto no-comments lint fails closed on a missing base ref
      Given a base ref that does not exist
      When the no-comments lint runs against that base ref
      Then it exits non-zero
      And stderr names the missing base ref

  Rule: Repo conformance passes without requiring rendered Markdown for upstream fork

    Scenario: alto suite runs the Phase 4 gates and passes check-repo-standard
      When the Phase 4 gate check runs on dev
      Then the declared gherkin-runner and no-comments lint pass
