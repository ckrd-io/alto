#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
  TMP=$(mktemp -d)
}

teardown() {
  rm -rf "$TMP"
}

agents_line() {
  grep -E "^$1:" "$REPO_ROOT/AGENTS.md"
}

make_repo() {
  local dir=$1
  mkdir -p "$dir/features" "$dir/scripts" "$dir/tests/bats"
  git -C "$dir" init -q -b dev
  git -C "$dir" config user.name drbot
  git -C "$dir" config user.email drbot@taqtiqa.com
  printf '%s\n' 'comments: upstream-preserve' 'gherkin-runner: scripts/gherkin-run' 'shell-runner: bats' > "$dir/AGENTS.md"
  cp "$REPO_ROOT/scripts/gherkin-run" "$dir/scripts/gherkin-run" 2>/dev/null || true
  cp "$REPO_ROOT/scripts/lint-no-comments" "$dir/scripts/lint-no-comments" 2>/dev/null || true
  cp "$REPO_ROOT/scripts/repo-standard.sh" "$dir/scripts/repo-standard.sh" 2>/dev/null || true
  chmod +x "$dir/scripts/"* 2>/dev/null || true
  printf '%s\n' 'Feature: ok' '  Scenario: bound scenario' '    Given a step' > "$dir/features/ok.feature"
  printf '%s\n' '@test "bound scenario" {' '  true' '}' > "$dir/tests/bats/ok.bats"
  printf '%s\n' '#!/bin/sh' 'echo ok' > "$dir/scripts/ok.sh"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m base
  git -C "$dir" branch -M dev
  git -C "$dir" update-ref refs/remotes/origin/dev HEAD
}

@test "alto root AGENTS.md declares upstream-preserve, an executable gherkin-runner command, and bats" {
  [ -f "$REPO_ROOT/AGENTS.md" ]
  [ "$(agents_line comments | wc -l)" -eq 1 ]
  agents_line comments | grep -qx 'comments: upstream-preserve'
  [ "$(agents_line gherkin-runner | wc -l)" -eq 1 ]
  cmd=$(agents_line gherkin-runner | sed 's/^gherkin-runner:[[:space:]]*//')
  [ -n "$cmd" ]
  case "$cmd" in opt-out*) false ;; esac
  [ -x "$REPO_ROOT/${cmd%% *}" ]
  [ "$(agents_line shell-runner | wc -l)" -eq 1 ]
  agents_line shell-runner | grep -qx 'shell-runner: bats'
}

@test "alto gate fails closed when root AGENTS.md is missing" {
  make_repo "$TMP/r"
  rm "$TMP/r/AGENTS.md"
  run "$TMP/r/scripts/repo-standard.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"AGENTS.md"* ]]
}

@test "alto gate fails closed when root AGENTS.md omits the comments line" {
  make_repo "$TMP/r"
  printf '%s\n' 'gherkin-runner: scripts/gherkin-run' 'shell-runner: bats' > "$TMP/r/AGENTS.md"
  run "$TMP/r/scripts/repo-standard.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"comments:"* ]]
}

@test "alto gate fails closed when root AGENTS.md omits the gherkin-runner line" {
  make_repo "$TMP/r"
  printf '%s\n' 'comments: upstream-preserve' 'shell-runner: bats' > "$TMP/r/AGENTS.md"
  run "$TMP/r/scripts/repo-standard.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"gherkin-runner:"* ]]
}

@test "alto gate fails closed when root AGENTS.md omits the shell-runner line" {
  make_repo "$TMP/r"
  printf '%s\n' 'comments: upstream-preserve' 'gherkin-runner: scripts/gherkin-run' > "$TMP/r/AGENTS.md"
  run "$TMP/r/scripts/repo-standard.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"shell-runner:"* ]]
}

@test "alto gherkin-runner executes every owned feature under features/" {
  make_repo "$TMP/r"
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -eq 0 ]
  [[ "$output" == *"scenarios"* ]]
  [[ "$output" == *"steps"* ]]
  echo "$output" | grep -Eq '[1-9][0-9]* scenarios'
  echo "$output" | grep -Eq '[1-9][0-9]* steps'
}

@test "alto gherkin-runner fails on a feature file that contains only a Feature header" {
  make_repo "$TMP/r"
  printf '%s\n' 'Feature: empty' > "$TMP/r/features/empty.feature"
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
}

@test "alto gherkin-runner fails on a scenario that has no steps" {
  make_repo "$TMP/r"
  printf '%s\n' 'Feature: bare' '  Scenario: no steps' > "$TMP/r/features/bare.feature"
  printf '%s\n' '@test "no steps" {' '  true' '}' >> "$TMP/r/tests/bats/ok.bats"
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
}

@test "alto gherkin-runner fails on a pending step" {
  make_repo "$TMP/r"
  printf '%s\n' 'Feature: p' '  Scenario: bound scenario' '    Given pending' > "$TMP/r/features/p.feature"
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
}

@test "alto gherkin-runner fails on an undefined step" {
  make_repo "$TMP/r"
  printf '%s\n' 'Feature: u' '  Scenario: unbound scenario' '    Given a step' > "$TMP/r/features/u.feature"
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
}

@test "alto gherkin-runner fails on a skipped step" {
  make_repo "$TMP/r"
  printf '%s\n' 'Feature: s' '  Scenario: bound scenario' '    Given skipped' > "$TMP/r/features/s.feature"
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
}

@test "alto no-comments lint passes on unchanged dev branch" {
  run "$REPO_ROOT/scripts/lint-no-comments" --base origin/dev
  [ "$status" -eq 0 ]
}

@test "alto no-comments lint rejects a new explanatory comment in an owned scripts addition" {
  make_repo "$TMP/r"
  printf '%s\n' '# explanatory comment' >> "$TMP/r/scripts/ok.sh"
  git -C "$TMP/r" add scripts/ok.sh
  git -C "$TMP/r" commit -q -m comment
  run "$TMP/r/scripts/lint-no-comments" --base origin/dev
  [ "$status" -ne 0 ]
}

@test "alto no-comments lint rejects a new explanatory comment in an owned tests/bats addition" {
  make_repo "$TMP/r"
  printf '%s\n' '# explanatory comment' >> "$TMP/r/tests/bats/ok.bats"
  git -C "$TMP/r" add tests/bats/ok.bats
  git -C "$TMP/r" commit -q -m comment
  run "$TMP/r/scripts/lint-no-comments" --base origin/dev
  [ "$status" -ne 0 ]
}

@test "alto no-comments lint permits a shebang on line 1 of an owned scripts addition" {
  make_repo "$TMP/r"
  printf '%s\n' '#!/usr/bin/env bash' 'echo hi' > "$TMP/r/scripts/new.sh"
  git -C "$TMP/r" add scripts/new.sh
  git -C "$TMP/r" commit -q -m shebang
  run "$TMP/r/scripts/lint-no-comments" --base origin/dev
  [ "$status" -eq 0 ]
}

@test "alto no-comments lint permits a shellcheck directive in an owned scripts addition" {
  make_repo "$TMP/r"
  printf '%s\n' '# shellcheck disable=SC2034' >> "$TMP/r/scripts/ok.sh"
  git -C "$TMP/r" add scripts/ok.sh
  git -C "$TMP/r" commit -q -m pragma
  run "$TMP/r/scripts/lint-no-comments" --base origin/dev
  [ "$status" -eq 0 ]
}

@test "alto no-comments lint ignores a comment that already exists on origin/dev when the diff adds only code" {
  make_repo "$TMP/r"
  printf '%s\n' '# existing comment' >> "$TMP/r/scripts/ok.sh"
  git -C "$TMP/r" add scripts/ok.sh
  git -C "$TMP/r" commit -q -m existing
  git -C "$TMP/r" update-ref refs/remotes/origin/dev HEAD
  printf '%s\n' 'echo added' >> "$TMP/r/scripts/ok.sh"
  git -C "$TMP/r" add scripts/ok.sh
  git -C "$TMP/r" commit -q -m code
  run "$TMP/r/scripts/lint-no-comments" --base origin/dev
  [ "$status" -eq 0 ]
}

@test "alto no-comments lint preserves existing comments in an upstream chain file" {
  make_repo "$TMP/r"
  mkdir -p "$TMP/r/chain"
  printf '%s\n' '// upstream comment' 'fn a() {}' > "$TMP/r/chain/a.rs"
  git -C "$TMP/r" add chain/a.rs
  git -C "$TMP/r" commit -q -m chain
  git -C "$TMP/r" update-ref refs/remotes/origin/dev HEAD
  printf '%s\n' 'fn b() {}' >> "$TMP/r/chain/a.rs"
  git -C "$TMP/r" add chain/a.rs
  git -C "$TMP/r" commit -q -m code
  run "$TMP/r/scripts/lint-no-comments" --base origin/dev
  [ "$status" -eq 0 ]
  grep -qx '// upstream comment' "$TMP/r/chain/a.rs"
}

@test "alto no-comments lint preserves existing comments in an upstream validator file" {
  make_repo "$TMP/r"
  mkdir -p "$TMP/r/validator"
  printf '%s\n' '// upstream comment' 'fn a() {}' > "$TMP/r/validator/a.rs"
  git -C "$TMP/r" add validator/a.rs
  git -C "$TMP/r" commit -q -m validator
  git -C "$TMP/r" update-ref refs/remotes/origin/dev HEAD
  printf '%s\n' 'fn b() {}' >> "$TMP/r/validator/a.rs"
  git -C "$TMP/r" add validator/a.rs
  git -C "$TMP/r" commit -q -m code
  run "$TMP/r/scripts/lint-no-comments" --base origin/dev
  [ "$status" -eq 0 ]
  grep -qx '// upstream comment' "$TMP/r/validator/a.rs"
}

@test "alto no-comments lint fails closed on a missing base ref" {
  make_repo "$TMP/r"
  run "$TMP/r/scripts/lint-no-comments" --base refs/heads/does-not-exist
  [ "$status" -ne 0 ]
  [[ "$output" == *"does-not-exist"* ]]
}

@test "alto Phase 4 gate exits 0 on dev with no rendered Markdown files" {
  make_repo "$TMP/r"
  run "$TMP/r/scripts/repo-standard.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"gherkin-run"* ]]
  [[ "$output" == *"lint-no-comments"* ]]
}

@test "alto Phase 4 gate exits non-zero when the declared gherkin-runner fails" {
  make_repo "$TMP/r"
  printf '%s\n' 'Feature: empty' > "$TMP/r/features/empty.feature"
  run "$TMP/r/scripts/repo-standard.sh"
  [ "$status" -ne 0 ]
}

@test "alto Phase 4 gate exits non-zero when the no-comments lint fails" {
  make_repo "$TMP/r"
  printf '%s\n' '# explanatory comment' >> "$TMP/r/scripts/ok.sh"
  git -C "$TMP/r" add scripts/ok.sh
  git -C "$TMP/r" commit -q -m comment
  run "$TMP/r/scripts/repo-standard.sh"
  [ "$status" -ne 0 ]
}

@test "alto gherkin-runner fails when the matching bats test fails" {
  make_repo "$TMP/r"
  printf '%s\n' '@test "bound scenario" {' '  false' '}' > "$TMP/r/tests/bats/ok.bats"
  git -C "$TMP/r" add tests/bats/ok.bats
  git -C "$TMP/r" commit -q -m failbody
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
}

@test "alto gherkin-runner fails when the matching bats test skips" {
  make_repo "$TMP/r"
  printf '%s\n' '@test "bound scenario" {' '  skip "later"' '}' > "$TMP/r/tests/bats/ok.bats"
  git -C "$TMP/r" add tests/bats/ok.bats
  git -C "$TMP/r" commit -q -m skipbody
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
}

@test "nested gherkin-run does not re-execute phase4_docs.bats" {
  make_repo "$TMP/r"
  printf "%s\n" "Feature: nested" "  Scenario: nested probe" "    Given a step" > "$TMP/r/features/ok.feature"
  python3 - "$TMP/r/tests/bats/phase4_docs.bats" << "PY2"
import sys
from pathlib import Path
lines = [
    "@test " + chr(34) + "nested probe" + chr(34) + " {",
    "  echo run >> " + chr(34) + "$COUNT" + chr(34),
    "  run " + chr(34) + "$BATS_TEST_DIRNAME/../../scripts/gherkin-run" + chr(34) + " " + chr(34) + "$BATS_TEST_DIRNAME/../../features" + chr(34),
    "  [ " + chr(34) + "$status" + chr(34) + " -eq 0 ]",
    "}",
]
Path(sys.argv[1]).write_text(chr(10).join(lines) + chr(10))
PY2
  export COUNT="$TMP/count"
  : > "$COUNT"
  run timeout 20 "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  echo "STATUS=$status"
  echo "$output"
  echo "COUNT=$(wc -l < "$COUNT" 2>/dev/null || echo missing)"
  cat "$TMP/r/tests/bats/phase4_docs.bats"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$COUNT")" -eq 1 ]
}

@test "runner executes the bound bats test even when a nested-run marker is set" {
  make_repo "$TMP/r"
  rm -f "$TMP/r/tests/bats/ok.bats"
  python3 - "$TMP/r/tests/bats/phase4_docs.bats" << 'PY2'
import sys
from pathlib import Path
q = chr(34)
lines = [
    "@test " + q + "bound scenario" + q + " {",
    "  echo ran >> " + q + "$COUNT" + q,
    "}",
]
Path(sys.argv[1]).write_text(chr(10).join(lines) + chr(10))
PY2
  export COUNT="$TMP/count"
  : > "$COUNT"
  export ALTO_GHERKIN_RUNNING=1
  printf '%s
' "1" > /tmp/alto-gherkin-running
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$COUNT")" -eq 1 ]
}

@test "undefined step inside a bound scenario fails" {
  make_repo "$TMP/r"
  mkdir -p "$TMP/r/tests/steps"
  printf '%s
' 'defined ^a step$' > "$TMP/r/tests/steps/default.steps"
  printf '%s
' 'Feature: u' '  Scenario: bound scenario' '    Given a step that has no definition' > "$TMP/r/features/ok.feature"
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
  [[ "$output" == *"undefined step"* ]]
}

@test "pending step inside a bound scenario fails" {
  make_repo "$TMP/r"
  mkdir -p "$TMP/r/tests/steps"
  printf '%s
' 'defined ^a step$' 'pending ^the implementation is not ready$' > "$TMP/r/tests/steps/default.steps"
  printf '%s
' 'Feature: p' '  Scenario: bound scenario' '    Given the implementation is not ready' > "$TMP/r/features/ok.feature"
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
  [[ "$output" == *"pending step"* ]]
}

@test "skipped step inside a bound scenario fails" {
  make_repo "$TMP/r"
  mkdir -p "$TMP/r/tests/steps"
  printf '%s
' 'defined ^a step$' 'skipped ^the step is deferred$' > "$TMP/r/tests/steps/default.steps"
  printf '%s
' 'Feature: s' '  Scenario: bound scenario' '    Given the step is deferred' > "$TMP/r/features/ok.feature"
  run "$TMP/r/scripts/gherkin-run" "$TMP/r/features"
  [ "$status" -ne 0 ]
  [[ "$output" == *"skipped step"* ]]
}

@test "no-comments lint rejects noqa, type ignore, pragma, and SPDX comments" {
  make_repo "$TMP/r"
  printf '%s
' '# noqa' '# type: ignore' '# pragma: no cover' '# SPDX-License-Identifier: MIT' >> "$TMP/r/scripts/ok.sh"
  git -C "$TMP/r" add scripts/ok.sh
  git -C "$TMP/r" commit -q -m extras
  run "$TMP/r/scripts/lint-no-comments" --base origin/dev
  [ "$status" -ne 0 ]
}
