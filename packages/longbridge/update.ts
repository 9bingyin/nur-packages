#!/usr/bin/env nix
/*
#! nix shell --inputs-from . nixpkgs#bun --command bun
*/

import { Buffer } from 'node:buffer'
import { join } from 'node:path'

const RELEASE_URL =
  'https://assets.lbkrs.com/github/release/longbridge-desktop/stable/'
const SOURCES_PATH = join(import.meta.dir, 'sources.json')
const VERSION = /^\d+\.\d+\.\d+$/

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function sourceFor(
  assets: readonly unknown[],
  version: string,
  suffix: string,
) {
  const asset = assets
    .filter(isRecord)
    .find(
      ({ name }) =>
        typeof name === 'string' &&
        name.startsWith(`longbridge-v${version}-`) &&
        name.endsWith(`-${suffix}`),
    )
  if (
    asset === undefined ||
    typeof asset.url !== 'string' ||
    asset.url !== `${RELEASE_URL}${asset.name}` ||
    typeof asset.sha256 !== 'string' ||
    !/^[\da-f]{64}$/i.test(asset.sha256)
  ) {
    throw new Error(`Longbridge ${version} has no valid ${suffix} asset`)
  }
  return {
    url: asset.url,
    hash: `sha256-${Buffer.from(asset.sha256, 'hex').toString('base64')}`,
  }
}

const response = await fetch(`${RELEASE_URL}latest.json`, {
  signal: AbortSignal.timeout(30_000),
})
if (!response.ok) {
  throw new Error(
    `Longbridge release manifest returned HTTP ${response.status}`,
  )
}

const release: unknown = await response.json()
if (
  !isRecord(release) ||
  typeof release.version !== 'string' ||
  !VERSION.test(release.version) ||
  !Array.isArray(release.assets)
) {
  throw new Error('Invalid Longbridge stable release manifest')
}

const current: unknown = await Bun.file(SOURCES_PATH).json()
if (!isRecord(current) || typeof current.version !== 'string') {
  throw new Error('Could not determine the current Longbridge version')
}

if (Bun.semver.order(release.version, current.version) > 0) {
  const { version, assets } = release
  const sources = {
    version,
    'x86_64-linux': sourceFor(assets, version, 'linux-x86_64.deb'),
    'aarch64-darwin': sourceFor(assets, version, 'macos-aarch64.dmg'),
  }
  await Bun.write(SOURCES_PATH, `${JSON.stringify(sources, null, 2)}\n`)
}
