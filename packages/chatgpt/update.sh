#!/usr/bin/env nix
#! nix shell --inputs-from . nixpkgs#bash nixpkgs#curl nixpkgs#nix-update nixpkgs#xmlstarlet --command bash

set -euo pipefail

attr=${UPDATE_NIX_ATTR_PATH:-chatgpt}
base_url=https://persistent.oaistatic.com/codex-app-prod
appcast=$(curl -fsSL --max-time 30 \
  -A 'nur-packages (+https://github.com/9bingyin/nur-packages)' "$base_url/appcast.xml")
version=$(xmlstarlet sel -N sparkle=http://www.andymatuschak.org/xml-namespaces/sparkle \
  -t -v '/rss/channel/item[1]/sparkle:shortVersionString' <<<"$appcast")
url=$(xmlstarlet sel -t -v '/rss/channel/item[1]/enclosure[1]/@url' <<<"$appcast")
if [[ ! "$version" =~ ^[0-9]+([.][0-9]+)+$ || "$url" != "$base_url/ChatGPT-darwin-arm64-$version.zip" ]]; then
  echo 'ChatGPT appcast has an invalid version or download URL' >&2
  exit 1
fi

current=${UPDATE_NIX_OLD_VERSION:-$(nix eval --raw ".#$attr.version")}
if [[ "$version" == "$current" ]]; then
  version=skip
fi

nix-update --flake --version "$version" "$attr"
