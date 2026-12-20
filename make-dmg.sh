#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
work="$(mktemp -d "$PWD/.build/dmg.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
folder="$work/Rimlight"
mkdir -p "$folder"
ditto --norsrc Rimlight.app "$folder/Rimlight.app"
codesign --verify --all-architectures --strict "$folder/Rimlight.app"
cp "Quick Start.txt" "$folder/"
ditto --norsrc Samples "$folder/Samples"
ln -s /Applications "$folder/Applications"
# Author the HFS filesystem without mounting a writable disk image.
hdiutil makehybrid -o "$work/raw.dmg" "$folder" -hfs -hfs-volume-name Rimlight
hdiutil convert "$work/raw.dmg" -format UDZO -o "$work/Rimlight.dmg"
hdiutil verify "$work/Rimlight.dmg"
cp "$work/Rimlight.dmg" Rimlight-macOS.dmg
