#!/bin/bash
# Compile the shipping hooks and Sill's admission policies against a tiny host.
# No real listener, browser or account. Proxy tests use an isolated defaults suite.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here/../.."
out="$PWD/.build/mac-integration/tests"
mkdir -p "$out"
for file in Sources/SillHost/{OriginPolicy,AddressList,DoorPolicy,PairingWindow,AwayPolicy,HostConfig,DeviceSettings,VirtualDesktopSize}.swift \
            Sources/SillMenuBar/PairingWindowAddress.swift "$here"/{MacTailscale,MacDERPProxy}.swift; do
    sed -E '/^import (StreamProtocol|SillHostCore|SillTS)$/d' "$file" > "$out/$(basename "$file")"
done
python3 - "$here" "$out/main.swift" <<'PY'
from pathlib import Path
import runpy, sys
here = Path(sys.argv[1])
hooks = runpy.run_path(str(here / "prepare.py"))
source = (here / "Tests/main.swift").read_text()
Path(sys.argv[2]).write_text(source.replace("// HOOK", hooks["HOOK"]).replace("// ADDRESSES", hooks["ADDRESSES"]))
PY
xcrun swiftc -whole-module-optimization -package-name sill -Onone \
    Sources/StreamProtocol/*.swift "$out"/*.swift -o "$out/check"
"$out/check"
