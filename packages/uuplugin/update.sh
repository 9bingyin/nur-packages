#!/usr/bin/env nix
#! nix shell --inputs-from . nixpkgs#bash nixpkgs#coreutils nixpkgs#curl nixpkgs#jq nixpkgs#nix-update --command bash

set -euo pipefail

attr=${UPDATE_NIX_ATTR_PATH:-uuplugin}
version=$(curl -fsSL --max-time 30 'https://router.uu.163.com/api/plugin?type=steam-deck-plugin-x86_64' |
  jq -er '
    select(.status == "ok") | .url
    | capture("^https?://[^/]+/uuplugin/steam-deck-plugin-x86_64/v(?<version>[0-9]+[.][0-9]+[.][0-9]+)/uu[.]tar[.]gz([?#]|$)")
    | .version
  ')
current=${UPDATE_NIX_OLD_VERSION:-$(nix eval --raw ".#$attr.version")}

if [[ "$version" != "$current" ]] && printf '%s\n' "$current" "$version" | sort -CV; then
  nix-update --flake --version "$version" "$attr"
fi
