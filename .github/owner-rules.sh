#!/usr/bin/env bash
# The rules for the owner's files, applied to one pull request. The
# owner-files workflow runs this script in the version of the base branch, so
# a pull request cannot change the rules that judge it.
#
# The owner's files state what the owner decided, or enforce it: SPEC.md,
# every CLAUDE.md, CLAUDE.local.md and AGENTS.md, everything under a .claude/
# and everything under .github/. A pull request that changes one of them
# changes nothing else, so the owner reads exactly what the merge approves.
#
# Usage: owner-rules.sh <paths> <spec> <claude>
#
#   <paths>   file with the changed paths, one per line, old names included
#   <spec>    file with SPEC.md as the pull request leaves it, empty if absent
#   <claude>  the same for the CLAUDE.md at the top of the repo
set -euo pipefail

SPEC_MAX=60
CLAUDE_MAX=30

if [ $# -ne 3 ] || [ ! -f "$1" ] || [ ! -f "$2" ] || [ ! -f "$3" ]; then
  sed -n '11,15p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
fi
paths_file="$1"
spec_file="$2"
claude_file="$3"

failed=0
fail() {
  printf 'owner-files: %s\n' "$1" >&2
  failed=1
}

# Paths are compared in lower case: the file system of a Mac does not tell
# SPEC.md from spec.md.
is_owner_file() {
  local path
  path="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$path" in
    spec.md | .claude/* | */.claude/* | .github/*) return 0 ;;
  esac
  case "${path##*/}" in
    claude.md | claude.local.md | agents.md) return 0 ;;
  esac
  return 1
}

owner=""
other=""
while IFS= read -r path || [ -n "$path" ]; do
  [ -n "$path" ] || continue
  if is_owner_file "$path"; then
    owner="$owner  $path"$'\n'
  else
    other="$other  $path"$'\n'
  fi
done <"$paths_file"

if [ -n "$owner" ] && [ -n "$other" ]; then
  fail "the pull request changes the owner's files together with other files; split it"
  printf "the owner's files:\n%sother files:\n%s" "$owner" "$other" >&2
fi

# grep -c '' counts a last line without a newline too, which wc -l does not.
lines() { grep -c '' "$1" || true; }

spec_lines="$(lines "$spec_file")"
claude_lines="$(lines "$claude_file")"
if [ "$spec_lines" -gt "$SPEC_MAX" ]; then
  fail "SPEC.md has $spec_lines lines, the budget is $SPEC_MAX; remove a line first"
fi
if [ "$claude_lines" -gt "$CLAUDE_MAX" ]; then
  fail "CLAUDE.md has $claude_lines lines, the budget is $CLAUDE_MAX; remove a line first"
fi

if [ "$failed" -eq 0 ]; then
  printf 'owner-files: ok\n'
fi
exit "$failed"
