#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
read -r tag revision < Tailscale/upstream
git diff --exit-code --stat "$revision" -- . ':!Tailscale' ':!.github/workflows' ':!.github/README.md'
Tailscale/mac-bridge.sh
python3 Tailscale/mac-project.py
nightly=0
if [[ "$tag" = nightly ]]; then nightly=1; fi
# Do not select a local signing identity or install to /Applications.
SILL_SIGN_IDENTITY=- SILL_UNIVERSAL=1 SILL_CAMERA_EXTENSION=0 SILL_RELEASE_NIGHTLY="$nightly" \
    .build/ts-mac/source/Scripts/make-app.sh
Tailscale/mac-package.sh
