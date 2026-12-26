#!/usr/bin/env nix
#! nix shell --inputs-from . nixpkgs#bash nixpkgs#coreutils nixpkgs#curl nixpkgs#gnused nixpkgs#jq nixpkgs#nix-update nixpkgs#patch --command bash

set -euo pipefail

attr=${UPDATE_NIX_ATTR_PATH:-concord}
file=packages/concord/package.nix
repo=concord-net/concord
user_agent='nur-packages (+https://github.com/9bingyin/nur-packages)'

auth=()
token=${GITHUB_TOKEN:-${GH_TOKEN:-}}
if [[ -n $token ]]; then
  auth=(-H "Authorization: Bearer $token")
fi

commit=$(curl -fsSL --max-time 30 \
  -A "$user_agent" \
  -H 'Accept: application/vnd.github+json' \
  "${auth[@]}" \
  "https://api.github.com/repos/$repo/commits/main")
rev=$(jq -er '.sha | select(test("^[0-9a-f]{40}$"))' <<<"$commit")
date=$(jq -er '.commit.committer.date | .[0:10] | select(test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))' <<<"$commit")

current_rev=$(nix eval --raw ".#$attr.src.rev")
if [[ $rev == "$current_rev" ]]; then
  echo "concord is already at ${rev:0:12}"
  exit 0
fi

cargo_toml=$(curl -fsSL --max-time 30 -A "$user_agent" \
  "https://raw.githubusercontent.com/$repo/$rev/Cargo.toml")
cargo_version=$(awk '
  $0 == "[workspace.package]" { found = 1; next }
  found && /^\[/ { exit }
  found && /^version = "/ {
    if (match($0, /"[^"]+"/)) {
      print substr($0, RSTART + 1, RLENGTH - 2)
    }
    exit
  }
' <<<"$cargo_toml")
if [[ ! $cargo_version =~ ^[0-9]+([.][0-9]+)+$ ]]; then
  echo "Cargo.toml has no usable workspace version" >&2
  exit 1
fi

version="${cargo_version}-unstable-${date}"
backup=$(mktemp)
cp "$file" "$backup"
cleanup() {
  if (( $? != 0 )); then
    cp "$backup" "$file"
  fi
  rm -f "$backup"
}
trap cleanup EXIT

sed -i \
  -e "s|^    version = \".*\";\$|    version = \"$version\";|" \
  -e "s|rev = \"[0-9a-f]\\{40\\}\";|rev = \"$rev\";|" \
  "$file"
grep -Fq "version = \"$version\";" "$file"
grep -Fq "rev = \"$rev\";" "$file"

nix-update --flake --version=skip --custom-dep tsnetModules "$attr"

src=$(nix build --no-link --print-out-paths ".#$attr.src")
if ! patch --dry-run -p1 -d "$src" -i "$PWD/packages/concord/relax-go-toolchain.patch" >/dev/null; then
  echo "relax-go-toolchain.patch does not apply at $rev" >&2
  exit 1
fi

echo "concord updated to $version (${rev:0:12})"
