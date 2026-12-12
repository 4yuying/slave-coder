#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
/usr/bin/xcrun swiftc -O Sources/{ClapDetector,SoundTrigger,ArenaView,PixelCharacters,Whip}.swift Tests/main.swift -o "$scratch/check"
"$scratch/check" "$@"
