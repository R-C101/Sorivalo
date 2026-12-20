#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/modules
work="$(mktemp -d "$PWD/.build/dmg.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
folder="$work/Sorivalo"
mkdir -p "$folder"
ditto --norsrc Sorivalo.app "$folder/Sorivalo.app"
codesign --verify --all-architectures --strict "$folder/Sorivalo.app"
cp "Quick Start.txt" "$folder/"
ditto --norsrc Samples "$folder/Samples"
ln -s /Applications "$folder/Applications"
# Open the mounted volume in icon view with both real drag targets visible.
cp Installer/FinderLayout "$folder/.DS_Store"
xcrun swift -module-cache-path .build/modules Installer/Background.swift "$work"
tiffutil -cat "$work/installer-1.tiff" "$work/installer-2.tiff" -out "$folder/.background.tiff"

# makehybrid adds FinderInfo attributes to signed resources. Copy the
# staged directory directly so the mounted app passes strict validation.
hdiutil create -srcfolder "$folder" -fs HFS+ -volname Sorivalo -format UDZO "$work/Sorivalo.dmg"
hdiutil verify "$work/Sorivalo.dmg"
cp "$work/Sorivalo.dmg" Sorivalo-macOS.dmg
