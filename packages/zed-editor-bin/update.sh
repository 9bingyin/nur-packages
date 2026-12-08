#!/usr/bin/env nix
#! nix shell --inputs-from . nixpkgs#bash nixpkgs#curl nixpkgs#jq nixpkgs#nix-update --command bash

set -euo pipefail

version=$(curl -fsSL --max-time 30 \
  -A 'nur-packages (+https://github.com/9bingyin/nur-packages)' \
  -H 'Accept: application/json' \
  'https://cloud.zed.dev/releases/stable/latest/asset?os=macos&arch=aarch64&asset=zed' |
  jq -er '
    .version as $version
    | select(($version | test("^[0-9]+([.][0-9]+)+$")) and (.url | endswith("/v\($version)/Zed-aarch64.dmg")))
    | $version
  ')

nix-update --flake --version "$version" "${UPDATE_NIX_ATTR_PATH:-zed-editor-bin}"
