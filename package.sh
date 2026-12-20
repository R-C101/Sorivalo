#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work="$(mktemp -d "$PWD/.build/package.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
dist="$work/dist"
check="$work/check"
source_dir="$work/Sorivalo"
install_dir="$work/install"
mkdir -p "$dist" "$check" "$source_dir" "$install_dir"
ditto --norsrc .build/release/Sorivalo.app "$dist/Sorivalo.app"
cp "Quick Start.txt" "$dist/"
ditto --norsrc Samples "$dist/Samples"
ditto -c -k --norsrc "$dist" Sorivalo-macOS.zip
ditto -x -k Sorivalo-macOS.zip "$check"
codesign --verify --all-architectures --strict "$check/Sorivalo.app"
xcrun lipo "$check/Sorivalo.app/Contents/MacOS/Sorivalo" -verify_arch arm64 x86_64
echo "Verified both architectures and signature in $check/Sorivalo.app"
cp -R Audio Sources Tests Samples Installer build.sh package.sh make-dmg.sh test.sh README.md GUIDE.md DEVELOPMENT.md LICENSE "Quick Start.txt" PRODUCT.md DESIGN.md Info.plist Preview.png Styles.png .gitignore .swift-format "$source_dir/"
mkdir -p "$source_dir/Review/Previews"
cp Review/Previews/Sorivalo.mp4 Review/Previews/Sorivalo.gif Review/Previews/Sorivalo.png "$source_dir/Review/Previews/"
ditto -c -k --norsrc --keepParent "$source_dir" Sorivalo-Source.zip
unzip -tq Sorivalo-Source.zip

# Replace the bundle in a single filesystem operation. Overwriting a mapped
# executable in place can invalidate pages in a still-running copy of the app.
ditto --norsrc "$check/Sorivalo.app" "$install_dir/Sorivalo.app"
if [[ -d Sorivalo.app ]]; then
    # Only swap out an existing copy of this app, never an unrelated folder.
    [[ ! -L Sorivalo.app && "$(plutil -extract CFBundleIdentifier raw Sorivalo.app/Contents/Info.plist)" == "local.rishit.Rimlight" ]] || {
        echo "Unexpected app bundle at Sorivalo.app" >&2
        exit 1
    }
    xcrun swift -module-cache-path .build/modules -e '
        import Darwin
        if renamex_np(CommandLine.arguments[1], "Sorivalo.app", UInt32(RENAME_SWAP)) != 0 {
            perror("Could not replace Sorivalo.app")
            exit(1)
        }
    ' "$install_dir/Sorivalo.app"
else
    mv "$install_dir/Sorivalo.app" Sorivalo.app
fi
codesign --verify --strict --all-architectures Sorivalo.app
