#!/bin/bash
# Send only committed project source, with normal fast-forward Git semantics.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(git branch --show-current)" == main ]] || { echo "Use the main branch."; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Commit reviewed changes before syncing."; exit 1; }
[[ "$(git remote get-url --push origin)" == git@github.com:DANASWDW/xieyoufacai.git ]] ||
  { echo "Unexpected push destination."; exit 1; }
git diff HEAD --check
if git grep -qI -E -e 'gh[pousr]_[0-9A-Za-z]{24,}|github_pat_[A-Za-z0-9_]{30,}|BEGIN ([A-Z]+ )?PRIVATE KEY|/Users/[^/[:space:]]+/' HEAD -- . ':(exclude)scripts/sync-github.sh'; then
    echo 'Possible credential or private local path in tracked source; review before publishing.'
    exit 1
fi
push=(HEAD:refs/heads/main)
if [[ "${1:-}" == --release ]]; then
    version="$(sed -n 's|.*CFBundleShortVersionString</key><string>\([0-9][0-9.]*\)</string>.*|\1|p' build-mac.sh)"
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
    tag="v$version"
    if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
        [[ "$(git rev-parse "$tag^{commit}")" == "$(git rev-parse HEAD)" ]] ||
          { echo "Version already used. Bump the app version; never replace a release."; exit 1; }
    else
        git tag "$tag"
    fi
    push+=("refs/tags/$tag:refs/tags/$tag")
elif [[ $# -ne 0 ]]; then
    echo 'Usage: scripts/sync-github.sh [--release]'
    exit 1
fi
# GitHub may coalesce events for a new branch and tag in one push.
# Send the tag separately so the release workflow always sees a tag event.
git push origin "${push[0]}"
if [[ "${#push[@]}" -gt 1 ]]; then git push origin "${push[1]}"; fi
local_head="$(git rev-parse HEAD)"
remote_head="$(git ls-remote origin refs/heads/main | awk '{print $1}')"
[[ "$local_head" == "$remote_head" ]] || { echo 'Remote main differs after push.'; exit 1; }
printf '%s\n' "Synced $local_head to GitHub main."
