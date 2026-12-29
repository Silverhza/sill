#!/bin/bash
# The SwiftPM target links one universal static archive. No daemon or extension.
set -euo pipefail
cd "$(dirname "$0")/Bridge"
out="$PWD/../../.build/ts-mac"
mkdir -p "$out"/{arm64,x86_64}
python3 ../MacProxy/prepare.py
export GOOS=darwin CGO_ENABLED=1 GOFLAGS="-tags=ts_omit_logtail,sill_derp -modfile=../../.build/ts-mac/derp.mod"
go test -mod=readonly -count=1 -timeout=3m ./...
export CC="$(xcrun --sdk macosx --find clang)"
for arch in arm64 x86_64; do
    export GOARCH="$arch"
    if [ "$arch" = x86_64 ]; then export GOARCH=amd64; fi
    export CGO_CFLAGS="-isysroot $(xcrun --sdk macosx --show-sdk-path) -arch $arch -mmacosx-version-min=14.0"
    export CGO_LDFLAGS="$CGO_CFLAGS"
    go build -mod=readonly -trimpath -buildvcs=false -buildmode=c-archive -ldflags="-s -w" -o "$out/$arch/libSillTS.a" .
done
lipo -create "$out"/{arm64,x86_64}/libSillTS.a -output "$out/libSillTS.a"
GOARCH=arm64 python3 ../notices.py "$out/TailscaleNotices.txt"
