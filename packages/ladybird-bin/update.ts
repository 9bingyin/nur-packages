#!/usr/bin/env nix
/*
#! nix shell --inputs-from . nixpkgs#bun --command bun
*/

import { $ } from 'bun'
import sources from './sources.json'

const APT_URL = 'https://apt.ladybird.org/pool/main/l/ladybird/'
const DOWNLOAD_URL = 'https://download.ladybird.org/'
const VERSION = /^\d+(?:\.\d+)+$/
const compareVersions = new Intl.Collator('en', { numeric: true }).compare

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function isRelease(value: unknown): value is {
  version: string
  downloads: readonly unknown[]
} {
  return (
    isRecord(value) &&
    typeof value.version === 'string' &&
    VERSION.test(value.version) &&
    Array.isArray(value.downloads)
  )
}

function sourceFor(
  downloads: readonly unknown[],
  matches: (name: string) => boolean,
  baseUrl: string,
) {
  const asset = downloads
    .filter(isRecord)
    .find(({ name }) => typeof name === 'string' && matches(name))
  if (asset === undefined) return undefined
  const { name, url, sha256 } = asset
  if (
    typeof url !== 'string' ||
    url !== `${baseUrl}${name}` ||
    typeof sha256 !== 'string' ||
    !/^[\da-f]{64}$/i.test(sha256)
  ) {
    throw new Error(`Invalid Ladybird asset: ${name}`)
  }
  return {
    url,
    hash: `sha256-${Buffer.from(sha256, 'hex').toString('base64')}`,
  }
}

const response = await fetch(`${DOWNLOAD_URL}releases.json`, {
  headers: {
    Accept: 'application/json',
    'User-Agent': 'nur-packages (+https://github.com/9bingyin/nur-packages)',
  },
  signal: AbortSignal.timeout(30_000),
})
if (!response.ok) {
  throw new Error(`Ladybird release manifest returned HTTP ${response.status}`)
}
const manifest: unknown = await response.json()
if (
  !isRecord(manifest) ||
  manifest.format !== 1 ||
  !Array.isArray(manifest.releases)
) {
  throw new Error('Invalid Ladybird release manifest')
}

const releases = manifest.releases
  .filter(isRelease)
  .sort((left, right) => compareVersions(right.version, left.version))
for (const { version, downloads } of releases) {
  const ubuntu = (arch: string) =>
    sourceFor(
      downloads,
      (name) =>
        name.startsWith(`ladybird_${version}-`) &&
        name.endsWith(`~ubuntu26.04_${arch}.deb`),
      APT_URL,
    )
  const amd64 = ubuntu('amd64')
  const arm64 = ubuntu('arm64')
  const darwin = sourceFor(
    downloads,
    (name) => name === `ladybird-${version}-macOS-arm64.dmg`,
    `${DOWNLOAD_URL}macos/${version}/`,
  )
  if (!amd64 || !arm64 || !darwin) continue
  if (compareVersions(version, sources.version) <= 0) process.exit(0)

  for (const { url, hash } of [amd64, arm64, darwin]) {
    const name = `ladybird-${version}.${url.endsWith('.deb') ? 'deb' : 'dmg'}`
    await $`nix store prefetch-file --name ${name} --expected-hash ${hash} ${url}`
  }
  const updated = {
    version,
    'x86_64-linux': amd64,
    'aarch64-linux': arm64,
    'aarch64-darwin': darwin,
  }
  await Bun.write(
    `${import.meta.dir}/sources.json`,
    `${JSON.stringify(updated, null, 2)}\n`,
  )
  process.exit(0)
}
throw new Error('No Ladybird release has binaries for all supported systems')
