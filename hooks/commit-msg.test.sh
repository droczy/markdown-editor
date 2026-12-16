#!/usr/bin/env bash
# Tests for the commit-msg hook: messages and the verdict each one must get.
# Emojis are written as escapes, so that this file stays plain text. Run by
# check.sh.
set -euo pipefail

cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

failed=0
title=0
suffix=""

# Print that many letters.
pad() { printf '%*s' "$1" '' | tr ' ' x; }

# verdict <pass|fail> <message>: the message may hold printf escapes. The
# hook sees the message as a commit message, or as the title of a pull
# request when title is 1.
verdict() {
  local want="$1" got=pass
  printf '%b\n' "$2" >"$tmp/msg"
  COMMIT_MSG_TITLE="$title" COMMIT_MSG_SUFFIX="$suffix" ./commit-msg "$tmp/msg" >/dev/null 2>&1 || got=fail
  if [ "$got" != "$want" ]; then
    printf 'commit-msg.test: expected %s, got %s: %s\n' "$want" "$got" "$2" >&2
    failed=1
  fi
}

# The form of the header.
verdict pass "feat: add the first window"
verdict pass "fix(parser): keep a trailing space in a code span"
verdict pass "test: cover the empty document"
verdict pass "ci: run the checks on a mac"
verdict pass "docs: explain the setup\n\nThe body may say more, and end with a period."
verdict fail "add the first window"
verdict fail "feature: add the first window"
verdict fail "feat: Add the first window"
verdict fail "feat: add the first window."
verdict fail "feat(Parser): add the first window"

# The length of the header: 72 characters fit, 73 do not.
verdict pass "feat: $(pad 66)"
verdict fail "feat: $(pad 67)"

# Emojis, in the header and in the body.
verdict fail "feat: add a rocket \xf0\x9f\x9a\x80"
verdict fail "feat: add sparkles\n\nThe body has them too: \xe2\x9c\xa8"
verdict fail "fix: mend a heart \xe2\x9d\xa4\xef\xb8\x8f"
verdict pass "docs: keep an arrow \xe2\x86\x92 and an umlaut \xc3\xbc"

# What git adds to the file is not part of the message.
verdict pass "feat: add a fixture\n# a comment line with a rocket \xf0\x9f\x9a\x80"
verdict pass "feat: add a fixture\n# ------------------------ >8 ------------------------\n+\xf0\x9f\x9a\x80"

# Merge and fixup commits pass as commits, but not as titles.
verdict pass "Merge branch 'main' into topic"
verdict pass "fixup! feat: add the first window"
title=1
verdict fail "Merge branch 'main' into topic"
verdict fail "fixup! feat: add the first window"
verdict pass "feat: add the first window"

# What GitHub appends to a title counts towards the length.
suffix=" (#12)"
verdict pass "feat: $(pad 60)"
verdict fail "feat: $(pad 61)"

exit "$failed"
