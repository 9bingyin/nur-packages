#!/usr/bin/env nix
#! nix shell --inputs-from . nixpkgs#bash nixpkgs#curl nixpkgs#nix-update --command bash

set -euo pipefail

page=$(curl -fsSL --max-time 30 --http1.1 \
  -A 'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15' \
  'https://www.teamspeak.com/en/downloads/')
pattern='https://files[.]teamspeak-services[.]com/pre_releases/client/([0-9][0-9A-Za-z._+-]*)/teamspeak-client-arm[.]dmg'
if [[ ! "$page" =~ $pattern ]]; then
  echo 'Could not find teamspeak-client-arm.dmg on the downloads page' >&2
  exit 1
fi

nix-update --flake --version "${BASH_REMATCH[1]}" "${UPDATE_NIX_ATTR_PATH:-teamspeak6-client}"
