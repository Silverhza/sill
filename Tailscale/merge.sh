#!/bin/bash
# Run only in a clean, disposable checkout. No credentials or local remotes needed.
set -euo pipefail
sha="$1"
[[ "$sha" =~ ^[a-f0-9]{40}$ ]]
git diff --quiet
git diff --cached --quiet
git fetch --no-tags https://github.com/Saffsanity/sill.git "$sha"
if git merge-base --is-ancestor "$sha" HEAD; then exit 0; fi
export GIT_AUTHOR_NAME='github-actions[bot]' GIT_COMMITTER_NAME='github-actions[bot]'
export GIT_AUTHOR_EMAIL='41898282+github-actions[bot]@users.noreply.github.com'
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
git merge --no-ff --no-commit "$sha"
# Preserve the fork's workflows. GITHUB_TOKEN can't update workflow files, and
# new upstream publishing jobs should never be enrolled by an unattended sync.
git restore --source=HEAD --staged --worktree -- .github/workflows
if ! git diff --quiet --cached -- Tailscale; then
    echo "Upstream now uses the Tailscale/ directory. Review before merging." >&2
    exit 1
fi
git commit -m "Sync Saffsanity/sill main at $sha"
