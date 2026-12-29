#!/bin/bash
# Recreate the overlay from a clean upstream tree on each build.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/tailscale"
src="$out/source/iOSClient"
read -r tag revision < Tailscale/upstream
echo "Building Saffsanity/sill $tag ($revision)"
git diff --exit-code --stat "$revision" -- . ':!Tailscale' ':!.github/workflows'
mkdir -p "$out"
python3 Tailscale/prepare.py

(
    cd Tailscale/Bridge
    go version
    export GOOS=ios GOARCH=arm64 CGO_ENABLED=1 GOFLAGS="-tags=ts_omit_logtail"
    export CC="$(xcrun --sdk iphoneos --find clang)"
    export CGO_CFLAGS="-isysroot $(xcrun --sdk iphoneos --show-sdk-path) -arch arm64 -miphoneos-version-min=17.0"
    export CGO_LDFLAGS="$CGO_CFLAGS"
    go build -mod=readonly -trimpath -buildvcs=false -buildmode=c-archive -ldflags="-s -w" -o "$src/libSillTS.a" .
    python3 ../notices.py "$out/TailscaleNotices.txt"
)

xcodebuild -project "$src/Sill.xcodeproj" -scheme Sill -configuration Release \
    -destination "generic/platform=iOS" -derivedDataPath "$out/DerivedData" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    CURRENT_PROJECT_VERSION="$(git rev-list --count "$revision")" ARCHS=arm64 build

app="$out/Payload/Sill.app"
rm -rf "$out/Payload"
mkdir -p "$out/Payload"
ditto "$out/DerivedData/Build/Products/Release-iphoneos/Sill.app" "$app"
cp "$out/TailscaleNotices.txt" "$app/"
cp LICENSE "$app/Sill-LICENSE.txt"
if codesign -d "$app" 2>/dev/null; then
    echo "Unexpected signature on Sill.app" >&2
    exit 1
fi
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist")"
if [[ "$tag" != nightly && "v$version" != "$tag" ]]; then
    echo "Expected $tag, built $version" >&2
    exit 1
fi
xcrun lipo -verify_arch arm64 "$app/Sill"
# Catch an upstream change that silently drops our archive from the main app.
xcrun nm "$app/Sill" > "$out/symbols.txt"
grep -q ' _SillTSForward$' "$out/symbols.txt"
cd "$out"
ipa="Sill-$tag-${revision:0:8}-Tailscale-unsigned.ipa"
rm -f "$ipa"
COPYFILE_DISABLE=1 /usr/bin/zip -qry "$ipa" Payload
unzip -tq "$ipa"
shasum -a 256 "$ipa" | tee "$ipa.sha256"
echo "$out/$ipa"
