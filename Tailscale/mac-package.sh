#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
read -r tag revision < Tailscale/upstream
out="$PWD/.build/tailscale"
work="$PWD/.build/ts-mac"
mkdir -p "$out"
app="$work/source/.build/Sill.app"
exe="$app/Contents/MacOS/Sill"
channel=stable
if [[ "$tag" = nightly ]]; then channel=nightly; fi
# The source tree is already staged in CI, before the sync commit exists.
python3 - "$app/Contents/Info.plist" "$channel" "$revision" "$(git write-tree)" "$(git rev-list --count "$revision")" <<'PY'
import plistlib
from pathlib import Path
import sys
path = Path(sys.argv[1])
info = plistlib.loads(path.read_bytes())
info.update(SillReleaseChannel=sys.argv[2], SillCommit=sys.argv[3],
            SillForkRevision=sys.argv[4], CFBundleVersion=sys.argv[5])
path.write_bytes(plistlib.dumps(info, sort_keys=False))
PY
cp "$work/TailscaleNotices.txt" "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/Sill-LICENSE.txt"
# Keep the signing panel's strings separate from the official app catalogs.
for table in Tailscale/Updates/Strings/*.strings; do
    locale="$(basename "$table" .strings)"
    target="$app/Contents/Resources/$locale.lproj"
    mkdir -p "$target"
    plutil -convert binary1 -o "$target/ForkSigning.strings" "$table"
done
for arch in arm64 x86_64; do
    xcrun lipo -verify_arch "$arch" "$exe"
    xcrun nm -arch "$arch" "$exe" > "$work/symbols-$arch.txt"
    grep -q ' _SillTSGate$' "$work/symbols-$arch.txt"
    grep -q ' _SillTSListen$' "$work/symbols-$arch.txt"
    grep -q ' _SillTSSetDERPProxy$' "$work/symbols-$arch.txt"
    grep -q ' _SillTSDERPStatus$' "$work/symbols-$arch.txt"
done
xcrun strip -S -x "$exe"
# Re-sign after stripping and adding release data, without debug entitlements.
codesign --force --options runtime --timestamp=none --sign - "$app"
codesign --verify --strict --deep "$app"
name="Sill-$tag-${revision:0:8}-Tailscale-macOS.zip"
cd "$out"
rm -f "$name"
ditto -c -k --keepParent --norsrc --noextattr "$app" "$name"
unzip -tq "$name"
shasum -a 256 "$name" | tee "$name.sha256"
