#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p Portable/renderer/art
xcrun swiftc -O Sources/{ArenaView,PixelCharacters,Whip}.swift Tools/ExportArt/main.swift -o "$scratch/export-art"
"$scratch/export-art" "$PWD/Portable/renderer/art"
