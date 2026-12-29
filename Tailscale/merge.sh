#!/bin/bash
# Stage the exact tagged source in a disposable checkout of the fork's main
# branch, keeping its integration and the destination branch's workflow files.
set -euo pipefail
base="$1"
tag="$2"
revision="$3"
[[ "$tag" =~ ^(nightly|v[0-9]+\.[0-9]+\.[0-9]+)$ ]]
[[ "$base" =~ ^[a-f0-9]{40}$ && "$revision" =~ ^[a-f0-9]{40}$ ]]
previous="$(git show "$base:Tailscale/upstream" | cut -d' ' -f2)"
paths=(. ':!Tailscale' ':!.github/workflows' ':!.github/README.md')
git diff --quiet
git diff --cached --quiet
# Stop if somebody edited the upstream portion of the destination branch.
git diff --exit-code --stat "$previous" "$base" -- "${paths[@]}"
git fetch --no-tags https://github.com/Saffsanity/sill.git "refs/tags/$tag"
test "$(git rev-parse 'FETCH_HEAD^{commit}')" = "$revision"
if git cat-file -e "$revision:Tailscale" 2>/dev/null; then
    echo "Upstream now uses Tailscale/. Review before syncing." >&2
    exit 1
fi
git restore --source="$revision" --staged --worktree -- "${paths[@]}"
git restore --source="$base" --staged --worktree -- .github/workflows
git diff --exit-code --stat --cached "$revision" -- "${paths[@]}"
printf '%s %s\n' "$tag" "$revision" > Tailscale/upstream
git add Tailscale/upstream
