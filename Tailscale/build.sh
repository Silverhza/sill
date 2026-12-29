#!/bin/bash
# Recreate the overlay from a clean upstream tree on each build.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/tailscale"
src="$out/source/iOSClient"
read -r tag revision < Tailscale/upstream
# Increment the offset for iOS fixes released against an unchanged upstream.
# Keep it on later releases so the build number continues to increase.
read -r offset < Tailscale/ios-build-offset
[[ "$offset" =~ ^(0|[1-9][0-9]{0,7})$ ]]
upstream_build="$(git rev-list --count "$revision")"
echo "Building Saffsanity/sill $tag ($revision)"
git diff --exit-code --stat "$revision" -- . ':!Tailscale' ':!.github/workflows' ':!.github/README.md'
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
    CURRENT_PROJECT_VERSION="$((upstream_build + offset))" ARCHS=arm64 build

Tailscale/package.sh "$out" "$tag" "$revision"
