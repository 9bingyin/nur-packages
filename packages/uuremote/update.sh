#!/usr/bin/env nix
#! nix shell --inputs-from . nixpkgs#bash nixpkgs#coreutils nixpkgs#curl nixpkgs#nix-update --command bash

set -euo pipefail

attr=${UPDATE_NIX_ATTR_PATH:-uuremote}
location=$(curl -fsS --max-time 30 -o /dev/null -w '%{redirect_url}' \
  -A 'nur-packages (+https://github.com/9bingyin/nur-packages)' \
  'https://api.nrd.nie.163.com/api/v1/release/dl/4?channel=gwqd')
pattern='uuyc[._-]v?([0-9]+([.][0-9]+)+)(_nochannel)?[.]pkg'
if [[ ! "$location" =~ $pattern ]]; then
  echo 'Could not find a UU Remote version in the release redirect' >&2
  exit 1
fi
version=${BASH_REMATCH[1]}
current=${UPDATE_NIX_OLD_VERSION:-$(nix eval --raw ".#$attr.version")}

if [[ "$version" != "$current" ]] && printf '%s\n' "$current" "$version" | sort -CV; then
  nix-update --flake --version "$version" "$attr"
fi
