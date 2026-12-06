#!/usr/bin/env nix
/*
#! nix shell --inputs-from . nixpkgs#bun --command bun
*/
/** Update WowType, its bundled dictionary archive, and its Cargo vendor hash. */

import { join } from 'node:path'
import process from 'node:process'
import sources from './sources.json'

const ROOT = join(import.meta.dir, '../..')
const SOURCES_PATH = join(import.meta.dir, 'sources.json')
const RELEASES_URL =
  'https://api.github.com/repos/Gloridust/WowType/releases/latest'
const USER_AGENT = 'nur-packages (+https://github.com/9bingyin/nur-packages)'
const VERSION_RE = /^\d+(?:\.\d+)+$/
const DATA_ASSET_RE = /^wowtype-data-rime-ice-([0-9.]+)\.tar\.gz$/
const GOT_HASH_RE = /got:\s+(sha256-[A-Za-z0-9+/=]+)/
const FAKE_HASH = 'sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='

type Sources = Readonly<{
  version: string
  srcHash: string
  cargoHash: string
  data: Readonly<{
    version: string
    hash: string
  }>
}>

type ReleaseInfo = Readonly<{
  dataUrl: string
  dataVersion: string
  tag: string
  version: string
}>

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function run(
  command: readonly string[],
  options: Readonly<{ allowFailure?: boolean; capture?: boolean }> = {},
): Readonly<{ exitCode: number; stderr: string; stdout: string }> {
  const result = Bun.spawnSync([...command], {
    cwd: ROOT,
    stderr: options.capture ? 'pipe' : 'inherit',
    stdout: options.capture ? 'pipe' : 'inherit',
  })
  const stdout = result.stdout?.toString() ?? ''
  const stderr = result.stderr?.toString() ?? ''
  if (!options.allowFailure && result.exitCode !== 0) {
    throw new Error(
      `Command failed with exit code ${result.exitCode}: ${command.join(' ')}\n${stderr.trim()}`,
    )
  }
  return { exitCode: result.exitCode, stderr, stdout }
}

function githubHeaders(): Record<string, string> {
  const headers: Record<string, string> = {
    Accept: 'application/vnd.github+json',
    'User-Agent': USER_AGENT,
  }
  const token = process.env.GH_TOKEN ?? process.env.GITHUB_TOKEN
  if (token !== undefined && token !== '') {
    headers.Authorization = `Bearer ${token}`
  }
  return headers
}

async function latestRelease(): Promise<ReleaseInfo> {
  const response = await fetch(RELEASES_URL, {
    headers: githubHeaders(),
    signal: AbortSignal.timeout(30_000),
  })
  if (!response.ok) {
    throw new Error(
      `GitHub latest release request failed with HTTP ${response.status} ${response.statusText}`,
    )
  }
  const payload: unknown = await response.json()
  if (
    !isRecord(payload) ||
    typeof payload.tag_name !== 'string' ||
    !Array.isArray(payload.assets)
  ) {
    throw new Error('GitHub latest release payload has an unexpected shape')
  }
  const tag = payload.tag_name
  const version = tag.replace(/^v/, '')
  if (!VERSION_RE.test(version)) {
    throw new Error(`Unexpected WowType release tag: ${JSON.stringify(tag)}`)
  }
  for (const asset of payload.assets) {
    if (
      !isRecord(asset) ||
      typeof asset.name !== 'string' ||
      typeof asset.browser_download_url !== 'string'
    ) {
      continue
    }
    const match = DATA_ASSET_RE.exec(asset.name)
    if (match?.[1] !== undefined) {
      return {
        dataUrl: asset.browser_download_url,
        dataVersion: match[1],
        tag,
        version,
      }
    }
  }
  throw new Error(
    `Release ${tag} did not contain a wowtype-data-rime-ice archive`,
  )
}

function prefetchHash(url: string, unpack: boolean): string {
  const args = ['nix', 'store', 'prefetch-file']
  if (unpack) {
    args.push('--unpack')
  }
  args.push('--json', url)
  const payload: unknown = JSON.parse(run(args, { capture: true }).stdout)
  if (
    !isRecord(payload) ||
    typeof payload.hash !== 'string' ||
    !payload.hash.startsWith('sha256-')
  ) {
    throw new Error(`nix store prefetch-file returned no SRI hash for ${url}`)
  }
  return payload.hash
}

function defaultSystem(): string {
  return process.arch === 'arm64' ? 'aarch64-linux' : 'x86_64-linux'
}

function computeCargoHash(): string {
  const system = process.env.SYSTEM ?? defaultSystem()
  const result = run(
    ['nix', 'build', '--no-link', `.#packages.${system}.wowtype.cargoDeps`],
    { allowFailure: true, capture: true },
  )
  const hash = GOT_HASH_RE.exec(`${result.stderr}\n${result.stdout}`)?.[1]
  if (hash === undefined) {
    throw new Error(
      `Failed to extract cargoHash from cargoDeps build output:\n${result.stderr}`,
    )
  }
  return hash
}

async function writeSources(value: Sources): Promise<void> {
  await Bun.write(SOURCES_PATH, `${JSON.stringify(value, null, 2)}\n`)
}

async function main(): Promise<void> {
  const current: Sources = sources
  const release = await latestRelease()
  if (
    current.version === release.version &&
    current.data.version === release.dataVersion
  ) {
    console.log(
      `wowtype is already at ${release.version} (data ${release.dataVersion})`,
    )
    return
  }

  const original = await Bun.file(SOURCES_PATH).text()
  const srcHash = prefetchHash(
    `https://github.com/Gloridust/WowType/archive/refs/tags/${release.tag}.tar.gz`,
    true,
  )
  const dataHash = prefetchHash(release.dataUrl, false)

  const base: Sources = {
    version: release.version,
    srcHash,
    cargoHash: FAKE_HASH,
    data: {
      version: release.dataVersion,
      hash: dataHash,
    },
  }
  await writeSources(base)

  try {
    const cargoHash = computeCargoHash()
    await writeSources({ ...base, cargoHash })
  } catch (error) {
    await Bun.write(SOURCES_PATH, original)
    throw error
  }
}

try {
  await main()
} catch (error) {
  const message = error instanceof Error ? error.message : String(error)
  console.error(`error: ${message}`)
  process.exitCode = 1
}
