#!/bin/bash
# macOS smoke test. No accounts, device, Go toolchain or network access needed.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$PWD/.build/route-test"
mkdir -p "$out"
# As in Tests/checks/remote-rules, compile the upstream policy and wire types
# together so this test needs no changes to Sill's Swift package.
for name in RemoteDialPolicy SavedMacs; do
    sed '/^import StreamProtocol$/d' "iOSClient/$name.swift" > "$out/$name.swift"
done
xcrun swiftc -whole-module-optimization -Onone \
    Sources/StreamProtocol/*.swift "$out/RemoteDialPolicy.swift" "$out/SavedMacs.swift" \
    Tailscale/SillTailscale.swift Tailscale/iOS/LANFirst.swift \
    Tailscale/iOS/WiFiReturn.swift Tailscale/Tests/main.swift -o "$out/routes"
"$out/routes"
