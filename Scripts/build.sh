#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="$PWD/Clap Arcade.app"
stage="$(mktemp -d "$PWD/.clap-build.XXXXXXXX")"
bundle="$stage/Clap Arcade.app"
previous="$stage/Previous.app"
cleanup() {
    if [[ ! -e "$app" && -d "$previous" ]]; then mv "$previous" "$app"; fi
    rm -rf "$stage"
}
trap cleanup EXIT

mkdir -p "$bundle/Contents/MacOS"
cp Sources/Info.plist "$bundle/Contents/Info.plist"
/usr/bin/xcrun swiftc -O Sources/*.swift -o "$bundle/Contents/MacOS/Clap Arcade"
/usr/bin/codesign --force --sign - --entitlements Sources/ClapArcade.entitlements "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
if [[ -d "$app" ]]; then mv "$app" "$previous"; fi
mv "$bundle" "$app"
printf '%s\n' "$app"
