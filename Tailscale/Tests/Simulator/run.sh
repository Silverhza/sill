#!/bin/bash
# On Apple silicon, pass the UDID of an existing iOS 17+ simulator from
# xcrun simctl list devices available. Standalone spawn doesn't boot it.
set -euo pipefail
cd "$(dirname "$0")/../../.."

if [[ $# -ne 1 || "$(uname -m)" != arm64 ]]; then
    echo "Usage on Apple silicon: $0 <iOS simulator UDID>" >&2
    exit 2
fi
xcrun simctl list devices available --json | python3 -c '
import json, sys
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if ".iOS-" in runtime and int(runtime.split(".iOS-")[1].split("-")[0]) >= 17:
        if any(device["udid"] == sys.argv[1] for device in devices):
            sys.exit(0)
sys.exit("Expected an available iOS 17+ simulator UDID")
' "$1"

export SILL_SIMULATOR_UDID="$1"
export SILL_SMOKE_DIR="$PWD/.build/ios-tls-test"
mkdir -p "$SILL_SMOKE_DIR"
cd Tailscale/Bridge
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
target=arm64-apple-ios17.0-simulator
(
    export GOOS=ios GOARCH=arm64 CGO_ENABLED=1
    export CC="$(xcrun --sdk iphonesimulator --find clang)"
    export CGO_CFLAGS="-isysroot $sdk -target $target"
    export CGO_LDFLAGS="$CGO_CFLAGS"
    go build -mod=readonly -tags=ts_omit_logtail -trimpath -buildvcs=false \
        -buildmode=c-archive -o "$SILL_SMOKE_DIR/libSillTS.a" .
)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target "$target" \
    -import-objc-header "$SILL_SMOKE_DIR/libSillTS.h" ../Tests/Simulator/main.swift \
    "$SILL_SMOKE_DIR/libSillTS.a" -lresolv -framework SystemConfiguration -o "$SILL_SMOKE_DIR/probe"
go test -mod=readonly -count=1 -tags=ts_omit_logtail -v -timeout=75s ../Tests/Simulator/simulator_test.go
