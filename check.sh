#!/usr/bin/env bash
# Run every check of this repo. The pre-commit hook and the check workflow
# run this script. Stops at the first failing check. Changes nothing.
#
# Usage: ./check.sh [-h|--help]
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
cd "$REPO"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'
  exit 0
fi

say() { printf '%s\n' "$*"; }
die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

# The shell scripts of the repo, and their tests, which sit next to the
# script they test.
SCRIPTS="setup.sh check.sh build.sh hooks/commit-msg hooks/pre-commit .github/owner-rules.sh"
TESTS="$(git ls-files '*.test.sh')"

# The only files that may contain the name of the project.
NAME_FILES="README.md"

say "check: bash syntax"
for f in $SCRIPTS $TESTS; do
  bash -n "$f"
done

say "check: every script can be run"
# Git ignores a hook that is not executable, and says so only in passing.
for f in $SCRIPTS; do
  [ -x "$f" ] || die "$f is not executable"
done

say "check: shellcheck"
# shellcheck disable=SC2086 # deliberate word lists
shellcheck $SCRIPTS $TESTS

say "check: shfmt"
# shellcheck disable=SC2086
shfmt -d -i 2 -ci $SCRIPTS $TESTS

say "check: json"
for f in $(git ls-files '*.json'); do
  /usr/bin/python3 -I -m json.tool "$f" >/dev/null || die "invalid JSON in $f"
done

say "check: the tests of the scripts"
for t in $TESTS; do
  bash "$t"
done

say "check: the project name stays in its own files"
# The name is the title of the README. Renaming the project must mean
# changing NAME_FILES and nothing else, so no other tracked file may contain
# the name in any spelling: its words with or without a separator between
# them, in upper or lower case.
name="$(sed -n '1s/^# //p' README.md)"
[ -n "$name" ] || die "README.md does not start with the project name as its title"
pattern="$(printf '%s' "$name" | sed -E 's/[^[:alnum:]]+/[-_ .]?/g')"
excludes=""
for f in $NAME_FILES; do
  excludes="$excludes :(exclude)$f"
done
status=0
# shellcheck disable=SC2086 # deliberate word list
hits="$(git grep -n -i -E -e "$pattern" -- . $excludes)" || status=$?
# git grep exits with 1 when it finds nothing and with more on an error.
[ "$status" -le 1 ] || die "git grep failed while looking for the project name"
paths="$(git ls-files | grep -i -E -e "$pattern" || true)"
if [ -n "$hits$paths" ]; then
  printf 'error: the project name appears outside %s:\n' "$NAME_FILES" >&2
  [ -z "$hits" ] || printf '%s\n' "$hits" >&2
  [ -z "$paths" ] || printf '%s\n' "$paths" >&2
  exit 1
fi

say "check: the name of the GitHub account stays out of every file"
# The account that holds the repo may be renamed, so nothing may refer to it:
# no link, no package name and no identifier of the app. A workflow is told
# the name by GitHub; on a clone it is read from the remote.
account="${GITHUB_REPOSITORY_OWNER:-}"
if [ -z "$account" ]; then
  url="$(git remote get-url origin 2>/dev/null || true)"
  account="$(printf '%s' "$url" |
    sed -n -E 's#^(git@github\.com:|ssh://git@github\.com/|https://github\.com/)([^/]+)/.*#\2#p')"
fi
if [ -z "$account" ]; then
  say "skip: no remote on GitHub yet"
else
  status=0
  hits="$(git grep -n -i -F -e "$account" -- .)" || status=$?
  [ "$status" -le 1 ] || die "git grep failed while looking for the account name"
  paths="$(git ls-files | grep -i -F -e "$account" || true)"
  if [ -n "$hits$paths" ]; then
    printf 'error: the name of the GitHub account appears in a tracked file:\n' >&2
    [ -z "$hits" ] || printf '%s\n' "$hits" >&2
    [ -z "$paths" ] || printf '%s\n' "$paths" >&2
    exit 1
  fi
fi

say "check: no file marks work that is left to do"
# Work that is left to do is an issue, where the owner sees it; a mark in a
# file waits for a reader who may never come. The marks are put together here
# so that this file does not contain them itself.
marks="$(printf '%s%s|%s%s|%s%s' TO DO FIX ME XX X)"
status=0
hits="$(git grep -n -I -w -E -e "$marks" -- .)" || status=$?
[ "$status" -le 1 ] || die "git grep failed while looking for marks of work that is left to do"
if [ -n "$hits" ]; then
  printf 'error: a file marks work that is left to do; open an issue instead:\n' >&2
  printf '%s\n' "$hits" >&2
  exit 1
fi

say "check: gitleaks"
# Quiet unless it finds something; a finding is shown with its file and line
# and with the secret blanked out.
gitleaks dir --no-banner --redact --verbose --log-level warn .

say "check: the format of the Rust code"
cargo fmt --all --check

say "check: clippy"
# Cargo.toml says which lints apply and why. Here each of them is an error.
cargo clippy --quiet --workspace --all-targets --locked -- -D warnings

say "check: the tests of the Rust code"
cargo test --quiet --workspace --locked

# The frontend is written for AppKit, which only a Mac has. Elsewhere, as in
# the check workflow, the Rust side is all that can be checked.
if [ "$(uname -s)" = "Darwin" ]; then
  say "check: the format of the Swift code"
  swift format lint --strict --recursive mac/Package.swift mac/Sources mac/Tests

  # The output of the build and of the tests is shown only when they fail.
  say "check: the app builds"
  if ! log="$(./build.sh 2>&1)"; then
    printf '%s\n' "$log" >&2
    die "build.sh failed"
  fi

  say "check: the tests of the frontend"
  if ! log="$(swift test --package-path mac 2>&1)"; then
    printf '%s\n' "$log" >&2
    die "the tests of the frontend failed"
  fi
else
  say "skip: the frontend is built and tested on a Mac only"
fi

say "all checks passed"
