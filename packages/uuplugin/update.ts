#!/usr/bin/env nix
/*
#! nix shell --inputs-from . nixpkgs#bun nixpkgs#nix-update --command bun
*/

import { $ } from 'bun'

const response = await fetch(
  'https://router.uu.163.com/api/plugin?type=steam-deck-plugin-x86_64',
  { signal: AbortSignal.timeout(30_000) },
)
if (!response.ok) {
  throw new Error(`UU plugin update API returned HTTP ${response.status}`)
}

const release: unknown = await response.json()
if (
  typeof release !== 'object' ||
  release === null ||
  !('status' in release) ||
  release.status !== 'ok' ||
  !('url' in release) ||
  typeof release.url !== 'string'
) {
  throw new Error('UU plugin update API did not return a release URL')
}

const version =
  /^\/uuplugin\/steam-deck-plugin-x86_64\/v(\d+\.\d+\.\d+)\/uu\.tar\.gz$/.exec(
    new URL(release.url).pathname,
  )?.[1]
if (!version) {
  throw new Error(
    'Could not determine the version of the latest UU plugin release',
  )
}

const current =
  process.env.UPDATE_NIX_OLD_VERSION ??
  (await $`nix eval --raw .#uuplugin.version`.text()).trim()
if (Bun.semver.order(version, current) > 0) {
  await $`nix-update --flake --version ${version} uuplugin`
}
