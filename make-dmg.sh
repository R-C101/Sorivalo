#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
work="$(mktemp -d "$PWD/.build/dmg.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
folder="$work/Sorivalo"
mkdir -p "$folder"
ditto --norsrc Sorivalo.app "$folder/Sorivalo.app"
codesign --verify --all-architectures --strict "$folder/Sorivalo.app"
cp "Quick Start.txt" "$folder/"
ditto --norsrc Samples "$folder/Samples"
ln -s /Applications "$folder/Applications"
# Author the HFS filesystem without mounting a writable disk image.
hdiutil makehybrid -o "$work/raw.dmg" "$folder" -hfs -hfs-volume-name Sorivalo
hdiutil convert "$work/raw.dmg" -format UDZO -o "$work/Sorivalo.dmg"
hdiutil verify "$work/Sorivalo.dmg"
cp "$work/Sorivalo.dmg" Sorivalo-macOS.dmg
