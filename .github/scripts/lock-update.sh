#!/usr/bin/env bash
set -euo pipefail

if git diff --quiet -- flake.lock && git diff --cached --quiet -- flake.lock; then
  echo "flake.lock is already up to date"
  exit 0
fi

base="$(git rev-parse HEAD)"
git add flake.lock
git commit -m "flake.lock: update inputs"

ref=refs/heads/update/lock
remote=""
if git ls-remote --exit-code --refs origin "$ref" >/dev/null; then
  git fetch --quiet origin "$ref"
  remote="$(git rev-parse FETCH_HEAD)"
else
  status=$?
  if (( status != 2 )); then exit "$status"; fi
fi
if [[ -n $remote ]]; then
  foreign="$(
    git log --format=%an "$remote" "^${base}" |
      awk -v bot="${BOT_NAME:?}" 'NF && $0 != bot && $0 != "kodiakhq[bot]" { found = 1 } END { if (found) print "yes" }'
  )"
  if [[ $foreign == yes ]]; then
    echo "Skipping update/lock because it contains manual changes"
    exit 0
  fi
fi
existing="$(gh pr list --base "$BASE_BRANCH" --head update/lock --json number,isCrossRepository --jq 'map(select(.isCrossRepository == false))[0].number // empty')"
if [[ -n $remote && -n $existing ]]; then
  changed="$(git diff --name-only "$remote" HEAD -- flake.lock)"
  base_changes="$(git diff --name-only "$remote...$base" -- flake.lock)"
  if [[ -z $changed && -z $base_changes ]]; then
    echo "update/lock is already up to date"
    exit 0
  fi
fi
git push --force-with-lease="$ref:$remote" origin "HEAD:$ref"
if [[ -z $existing ]]; then
  gh pr create \
    --base "${BASE_BRANCH}" \
    --head update/lock \
    --title "flake.lock: update inputs" \
    --body "Automated update of flake inputs." \
    --label "Dependencies" \
    --label "Auto Merge"
fi
