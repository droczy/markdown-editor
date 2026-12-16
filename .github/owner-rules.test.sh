#!/usr/bin/env bash
# Tests for owner-rules.sh: constructed pull requests and the verdict each
# one must get. Run by check.sh.
set -euo pipefail

cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

failed=0

# Print that many lines.
lines() {
  local i=0
  while [ "$i" -lt "$1" ]; do
    printf 'line\n'
    i=$((i + 1))
  done
}

# verdict <pass|fail> <case> <lines of SPEC.md> <lines of CLAUDE.md> <path>...
verdict() {
  local want="$1" name="$2" got=pass
  lines "$3" >"$tmp/spec"
  lines "$4" >"$tmp/claude"
  shift 4
  printf '%s\n' "$@" >"$tmp/paths"
  ./owner-rules.sh "$tmp/paths" "$tmp/spec" "$tmp/claude" >/dev/null 2>&1 || got=fail
  if [ "$got" != "$want" ]; then
    printf 'owner-rules.test: %s: expected %s, got %s\n' "$name" "$want" "$got" >&2
    failed=1
  fi
}

# A pull request stays on one side.
verdict pass "code only" 0 0 code/a.txt README.md check.sh
verdict pass "the spec alone" 10 0 SPEC.md
verdict pass "the spec with the file that loads it" 10 5 SPEC.md CLAUDE.md
verdict pass "settings with a workflow" 0 0 .claude/settings.json .github/workflows/check.yml
verdict pass "names that only look alike" 0 0 docs/SPEC.md.txt notes/myclaude.md code/.github.txt

# A pull request that crosses the line.
verdict fail "the spec with code" 10 0 SPEC.md code/a.txt
verdict fail "the settings with code" 0 0 .claude/settings.json check.sh
verdict fail "a workflow with code" 0 0 .github/workflows/new.yml check.sh
verdict fail "these rules with code" 0 0 .github/owner-rules.sh check.sh
verdict fail "a rule file with code" 0 0 .claude/rules/style.md check.sh
verdict fail "a skill further down" 0 0 code/.claude/skills/build/SKILL.md code/a.txt
verdict fail "an instruction file further down" 0 0 code/CLAUDE.md code/a.txt
verdict fail "a local instruction file" 0 0 docs/CLAUDE.local.md README.md
verdict fail "an agents file" 0 0 AGENTS.md check.sh
verdict fail "another spelling of the spec" 0 0 spec.MD check.sh
verdict fail "the old name of a renamed file" 0 0 SPEC.md docs/plan.md

# The budgets hold for every pull request.
verdict pass "the spec at its budget" 60 0 SPEC.md
verdict fail "the spec over its budget" 61 0 SPEC.md
verdict pass "the instruction file at its budget" 0 30 CLAUDE.md
verdict fail "the instruction file over its budget" 0 31 CLAUDE.md
verdict fail "a spec over its budget in a pull request of code" 61 0 check.sh

# A last line without a newline counts as a line.
lines 60 >"$tmp/spec"
printf 'line' >>"$tmp/spec"
: >"$tmp/claude"
printf 'SPEC.md\n' >"$tmp/paths"
if ./owner-rules.sh "$tmp/paths" "$tmp/spec" "$tmp/claude" >/dev/null 2>&1; then
  printf 'owner-rules.test: 61 lines, the last without a newline: expected fail, got pass\n' >&2
  failed=1
fi

# A missing file is an error, not a pass.
if ./owner-rules.sh "$tmp/paths" "$tmp/spec" "$tmp/absent" >/dev/null 2>&1; then
  printf 'owner-rules.test: a missing file: expected fail, got pass\n' >&2
  failed=1
fi

exit "$failed"
