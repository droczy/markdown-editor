#!/usr/bin/env bash
# Build the app for macOS into build/: the Rust side as a library, the Swift
# side of the bridge between the two, the Swift frontend, and the bundle
# around them. Safe to run again; it builds only what changed.
#
# Usage: ./build.sh [--release] [-h|--help]
#
#   --release   optimize, for a build to work with; without it the build is
#               the quicker one that the checks use
#   -h, --help  show this help
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
cd "$REPO"

usage() {
  sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
}

say() { printf '%s\n' "$*"; }
die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

profile=debug
release=""
while [ $# -gt 0 ]; do
  case "$1" in
    --release)
      profile=release
      release="--release"
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf 'error: unknown option: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

[ "$(uname -s)" = "Darwin" ] || die "the app is built on macOS: its frontend is written for AppKit"

say "build: the core and its bridge"
# shellcheck disable=SC2086 # deliberately empty without --release
cargo build --locked $release -p editor-bridge
library="target/$profile/libeditor_bridge.a"

say "build: the Swift side of the bridge"
# The tool reads the compiled bridge and writes what Swift needs to call it.
# It is a tool of the build, so it is never built with --release.
cargo build --locked -p bridge-bindgen
bindgen="target/debug/bridge-bindgen"
fresh="$(mktemp -d)"
trap 'rm -rf "$fresh"' EXIT
mkdir -p "$fresh/Core" "$fresh/CoreFFI" "$fresh/lib"
"$bindgen" --swift-sources "$library" "$fresh/Core"
"$bindgen" --headers "$library" "$fresh/CoreFFI"
"$bindgen" --modulemap --module-name CoreFFI --modulemap-filename module.modulemap \
  "$library" "$fresh/CoreFFI"
cp "$library" "$fresh/lib/"

# Only what differs is replaced: a file that is written anew looks changed to
# the Swift build, which would then compile everything that depends on it.
generated="mac/Generated"
relink=0
for file in Core/Core.swift CoreFFI/CoreFFI.h CoreFFI/module.modulemap lib/libeditor_bridge.a; do
  if ! cmp -s "$fresh/$file" "$generated/$file"; then
    mkdir -p "$(dirname "$generated/$file")"
    cp "$fresh/$file" "$generated/$file"
    relink=1
  fi
done

say "build: the frontend"
products="$(swift build --package-path mac -c "$profile" --show-bin-path)"
# The Swift build does not know the library: it is only told where to look
# for it. So it would not link again when nothing but Rust has changed, and
# the app would keep the old core. Without its products it has to.
if [ "$relink" -eq 1 ]; then
  rm -rf "$products/App" "$products"/*.xctest
fi
swift build --package-path mac -c "$profile"

say "build: the bundle"
# The name of the app is the title of the README and stands nowhere else, so
# that renaming the project stays a change of that one line.
name="$(sed -n '1s/^# //p' README.md)"
[ -n "$name" ] || die "README.md does not start with the project name as its title"
app="build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$products/App" "$app/Contents/MacOS/$name"
cp mac/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleName -string "$name" "$app/Contents/Info.plist"
plutil -replace CFBundleExecutable -string "$name" "$app/Contents/Info.plist"
# A signature that names nobody. Without one for the bundle as a whole, the
# system does not take the files in it for parts of one app.
codesign --force --sign - "$app"

say "built: $app"
