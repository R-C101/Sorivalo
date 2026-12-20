#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work="$(mktemp -d "$PWD/.build/package.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
dist="$work/dist"
check="$work/check"
source_dir="$work/Rimlight"
install_dir="$work/install"
mkdir -p "$dist" "$check" "$source_dir" "$install_dir"
ditto --norsrc .build/release/Rimlight.app "$dist/Rimlight.app"
cp "Quick Start.txt" "$dist/"
ditto --norsrc Samples "$dist/Samples"
ditto -c -k --norsrc "$dist" Rimlight-macOS.zip
ditto -x -k Rimlight-macOS.zip "$check"
codesign --verify --all-architectures --strict "$check/Rimlight.app"
xcrun lipo "$check/Rimlight.app/Contents/MacOS/Rimlight" -verify_arch arm64 x86_64
echo "Verified both architectures and signature in $check/Rimlight.app"
cp -R Audio Sources Tests Samples build.sh package.sh make-dmg.sh test.sh README.md "Quick Start.txt" PRODUCT.md DESIGN.md Info.plist Preview.png Styles.png .gitignore .swift-format "$source_dir/"
ditto -c -k --norsrc --keepParent "$source_dir" Rimlight-Source.zip
unzip -tq Rimlight-Source.zip

# Replace the bundle in a single filesystem operation. Overwriting a mapped
# executable in place can invalidate pages in a still-running copy of the app.
ditto --norsrc "$check/Rimlight.app" "$install_dir/Rimlight.app"
if [[ -d Rimlight.app ]]; then
    # Only swap out an existing copy of this app, never an unrelated folder.
    [[ ! -L Rimlight.app && "$(plutil -extract CFBundleIdentifier raw Rimlight.app/Contents/Info.plist)" == "local.rishit.Rimlight" ]] || {
        echo "Unexpected app bundle at Rimlight.app" >&2
        exit 1
    }
    xcrun swift -module-cache-path .build/modules -e '
        import Darwin
        if renamex_np(CommandLine.arguments[1], "Rimlight.app", UInt32(RENAME_SWAP)) != 0 {
            perror("Could not replace Rimlight.app")
            exit(1)
        }
    ' "$install_dir/Rimlight.app"
else
    mv "$install_dir/Rimlight.app" Rimlight.app
fi
codesign --verify --strict --all-architectures Rimlight.app
