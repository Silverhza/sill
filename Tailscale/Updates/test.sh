#!/bin/bash
# Offline catalog tests against a staged copy of either Sill release channel.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/Sources"
cp -R "$root/Sources/SillMenuBar" "$stage/Sources/"
python3 "$here/prepare.py" "$stage"
swiftc -parse-as-library -module-name StreamProtocol -emit-library -static -emit-module \
  -emit-module-path "$stage/StreamProtocol.swiftmodule" "$root/Sources/StreamProtocol/Compatibility.swift" \
  -o "$stage/libStreamProtocol.a"
swiftc -I "$stage" -L "$stage" -lStreamProtocol \
  "$stage"/Sources/SillMenuBar/{UpdateChecker,UpdatePolicy,UpdateArchive,ForkUpdates,LocalArchive,LocalSignature,LocalInstall,SigningSettings}.swift \
  "$here/Tests/main.swift" -o "$stage/check"
"$stage/check" "$here/Strings"
swiftc "$here"/{LocalSignature,Tests/SignatureTests}.swift -o "$stage/signature"
"$stage/signature"
