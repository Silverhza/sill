#!/bin/bash
# Package an unsigned Release app, including any upstream widget extensions.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$1"
tag="$2"
revision="$3"
app="$out/Payload/Sill.app"
rm -rf "$out/Payload"
mkdir -p "$out/Payload"
ditto "$out/DerivedData/Build/Products/Release-iphoneos/Sill.app" "$app"
cp "$out/TailscaleNotices.txt" "$app/"
cp LICENSE "$app/Sill-LICENSE.txt"
for bundle in "$app" "$app"/PlugIns/*.appex; do
    [[ -d "$bundle" ]] || continue
    if codesign -d "$bundle" 2>/dev/null; then
        echo "Unexpected signature on $bundle" >&2
        exit 1
    fi
    exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$bundle/Info.plist")"
    # Remove local linker debug paths before publishing an unsigned build.
    xcrun strip -S -x "$bundle/$exe"
done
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
