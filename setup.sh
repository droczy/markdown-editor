#!/usr/bin/env bash
# Activate this repo's git hooks and name the tools its checks need.
# Safe to run again. Installs nothing.
#
# Usage: ./setup.sh [-n|--dry-run] [-h|--help]
#
#   -n, --dry-run  show what would change, change nothing
#   -h, --help     show this help
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
TOOLS="gitleaks shellcheck shfmt cargo swift"
DRY_RUN=0

usage() {
  sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
}

say() { printf '%s\n' "$*"; }
err() { printf 'error: %s\n' "$*" >&2; }

while [ $# -gt 0 ]; do
  case "$1" in
    -n | --dry-run) DRY_RUN=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      err "unknown option: $1"
      usage >&2
      exit 2
      ;;
  esac
  shift
done

activate_hooks() {
  local current
  current="$(git -C "$REPO" config --local --get core.hooksPath || true)"
  if [ "$current" = "hooks" ]; then
    say "skip: git hooks already active"
  elif [ "$DRY_RUN" -eq 1 ]; then
    say "would set: core.hooksPath = hooks"
  else
    git -C "$REPO" config --local core.hooksPath hooks
    say "set: core.hooksPath = hooks"
  fi
}

name_missing_tools() {
  local tool missing=0
  for tool in $TOOLS; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      err "$tool is missing"
      missing=1
    fi
  done
  # cargo is there as soon as rustup is. The version of Rust that the repo
  # fixes in rust-toolchain.toml is a download of its own.
  if command -v cargo >/dev/null 2>&1 && ! (cd "$REPO" && cargo --version >/dev/null 2>&1); then
    err "the version of Rust that rust-toolchain.toml fixes is missing; rustup toolchain install fetches it"
    missing=1
  fi
  if [ "$missing" -eq 1 ]; then
    err "install the missing tools, then run ./check.sh"
    exit 1
  fi
  say "ok: every tool is installed"
}

activate_hooks
name_missing_tools
say "done"
