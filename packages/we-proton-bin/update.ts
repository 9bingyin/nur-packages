#!/usr/bin/env nix
/*
#! nix shell --inputs-from . nixpkgs#bun --command bun
*/
/** Update WE-Proton for every variant system from GitHub releases. */

import { join } from 'node:path'
import process from 'node:process'

const ROOT = join(import.meta.dir, '../..')
const PACKAGE_PATH = join(import.meta.dir, 'package.nix')
const RELEASES_URL =
  'https://api.github.com/repos/SHORiN-KiWATA/we-proton/releases'
const USER_AGENT = 'nur-packages (+https://github.com/9bingyin/nur-packages)'
const RELEASES_PER_PAGE = 100
const MAX_RELEASE_PAGES = 10
// Same tags as nix-update `--version-regex=^(we-proton-.*)$`, limited to
// characters that can be written into a Nix string.
export const RELEASE_TAG = /^we-proton-[A-Za-z0-9][A-Za-z0-9._+-]*$/
const SRI_HASH = /^sha(?:256|512)-[A-Za-z0-9+/]+={0,2}$/
const VERSION_LINE = /^ {2}version = "([^"]+)";/m
const GOT_HASH = /got:\s+(sha(?:256|512)-[A-Za-z0-9+/]+={0,2})/
const NIX_FLAGS = [
  '--extra-experimental-features',
  'nix-command flakes',
  '--no-write-lock-file',
] as const

const EVAL_EXPRESSION = `
let
  flake = builtins.getFlake (toString ./.);
  lib = flake.inputs.nixpkgs.lib;
  packageFor =
    system:
    let
      pkgs = import flake.inputs.nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
    in
    (import ./default.nix { inherit pkgs; }).we-proton-bin;
  available = builtins.filter (
    system: (builtins.tryEval (packageFor system).version).success
  ) (builtins.attrNames flake.packages);
  pkg =
    if available == [ ] then
      throw "we-proton-bin is not evaluable on any flake system"
    else
      packageFor (builtins.head available);
  sriOf =
    src:
    let
      hash = src.outputHash;
      algo = src.outputHashAlgo;
    in
    if lib.hasPrefix "sha256-" hash || lib.hasPrefix "sha512-" hash then
      hash
    else
      builtins.convertHash {
        inherit hash;
        hashAlgo = if algo == null then "sha256" else algo;
        toHashFormat = "sri";
      };
  sourceOf =
    system:
    let
      src = (packageFor system).src;
      url = src.url or "";
    in
    {
      inherit system;
      hash = sriOf src;
      url = if url != "" then url else builtins.head src.urls;
    };
in
{
  version = pkg.version;
  sources = map sourceOf pkg.meta.platforms;
}
`

export type GitHubRelease = Readonly<{
  prerelease: boolean
  tag_name: string
}>

export type VariantSource = Readonly<{
  hash: string
  system: string
  url: string
}>

export type Evaluation = Readonly<{
  sources: readonly VariantSource[]
  version: string
}>

export type HashUpdate = Readonly<{
  newHash: string
  oldHash: string
  system: string
}>

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function attributePath(): string {
  const value = process.env.UPDATE_NIX_ATTR_PATH
  if (value === undefined || value === '') {
    return 'we-proton-bin'
  }
  return value
}

function run(
  command: readonly string[],
  options: Readonly<{ allowFailure?: boolean }> = {},
): Readonly<{ exitCode: number; stderr: string; stdout: string }> {
  const result = Bun.spawnSync([...command], {
    cwd: ROOT,
    stderr: 'pipe',
    stdout: 'pipe',
  })
  const stdout = result.stdout?.toString() ?? ''
  const stderr = result.stderr?.toString() ?? ''
  if (!options.allowFailure && result.exitCode !== 0) {
    throw new Error(
      `Command failed with exit code ${result.exitCode}: ${command[0]} ${command[1] ?? ''}\n${stderr.trim()}`,
    )
  }
  return { exitCode: result.exitCode, stderr, stdout }
}

function githubHeaders(): Record<string, string> {
  const headers: Record<string, string> = {
    Accept: 'application/vnd.github+json',
    'User-Agent': USER_AGENT,
    'X-GitHub-Api-Version': '2022-11-28',
  }
  const token = process.env.GITHUB_TOKEN ?? process.env.GH_TOKEN
  if (token !== undefined && token !== '') {
    headers.Authorization = `Bearer ${token}`
  }
  return headers
}

export function parseReleases(value: unknown): readonly GitHubRelease[] {
  if (!Array.isArray(value)) {
    throw new Error('GitHub releases payload is not an array')
  }
  return value.map((entry) => {
    if (!isRecord(entry)) {
      throw new Error('GitHub release entry is not an object')
    }
    const tag = entry.tag_name
    const prerelease = entry.prerelease
    if (tag !== undefined && typeof tag !== 'string') {
      throw new Error('GitHub release tag_name is invalid')
    }
    if (prerelease !== undefined && typeof prerelease !== 'boolean') {
      throw new Error('GitHub release prerelease flag is invalid')
    }
    return {
      prerelease: prerelease === true,
      tag_name: typeof tag === 'string' ? tag : '',
    }
  })
}

// GitHub returns releases newest first. The first stable tag that matches
// is the latest, including when a newer prerelease sits above it.
export function latestVersion(
  releases: readonly GitHubRelease[],
): string | null {
  for (const release of releases) {
    if (release.prerelease || !RELEASE_TAG.test(release.tag_name)) {
      continue
    }
    return release.tag_name
  }
  return null
}

export function currentVersion(text: string): string {
  const version = VERSION_LINE.exec(text)?.[1]
  if (version === undefined) {
    throw new Error('Failed to read current we-proton-bin version')
  }
  return version
}

export function urlAtVersion(
  url: string,
  oldVersion: string,
  newVersion: string,
): string {
  if (oldVersion === '' || !url.includes(oldVersion)) {
    throw new Error(
      `source URL does not contain version ${JSON.stringify(oldVersion)}: ${url}`,
    )
  }
  return url.split(oldVersion).join(newVersion)
}

function replaceOnce(
  text: string,
  needle: string,
  replacement: string,
  error: string,
): string {
  const parts = text.split(needle)
  if (parts.length !== 2) {
    throw new Error(error)
  }
  return parts.join(replacement)
}

export function updatePackageText(
  text: string,
  version: string,
  updates: readonly HashUpdate[],
): string {
  if (!RELEASE_TAG.test(version)) {
    throw new Error(
      `refusing to write unsafe version ${JSON.stringify(version)}`,
    )
  }
  if (updates.length === 0) {
    throw new Error('we-proton-bin has no platform sources to update')
  }
  const seen = new Set<string>()
  for (const update of updates) {
    if (!SRI_HASH.test(update.oldHash) || !SRI_HASH.test(update.newHash)) {
      throw new Error(`${update.system}: source hash is not SRI`)
    }
    if (update.newHash === update.oldHash) {
      throw new Error(`${update.system}: new source hash matches the old hash`)
    }
    if (seen.has(update.oldHash)) {
      throw new Error(
        `${update.system}: source hash is shared with another platform`,
      )
    }
    seen.add(update.oldHash)
  }
  if (VERSION_LINE.exec(text)?.[1] === undefined) {
    throw new Error('Failed to update we-proton-bin version')
  }
  let updated = text.replace(VERSION_LINE, () => `  version = "${version}";`)
  for (const update of updates) {
    updated = replaceOnce(
      updated,
      `hash = "${update.oldHash}";`,
      `hash = "${update.newHash}";`,
      `Failed to update we-proton-bin hash for ${update.system}`,
    )
  }
  return updated
}

export function parseEvaluation(value: unknown): Evaluation {
  if (
    !isRecord(value) ||
    typeof value.version !== 'string' ||
    !Array.isArray(value.sources)
  ) {
    throw new Error('we-proton-bin evaluation has an unexpected shape')
  }
  if (value.sources.length === 0) {
    throw new Error('we-proton-bin has no platforms')
  }
  const sources = value.sources.map((source) => {
    if (
      !isRecord(source) ||
      typeof source.system !== 'string' ||
      typeof source.url !== 'string' ||
      typeof source.hash !== 'string'
    ) {
      throw new Error('we-proton-bin source evaluation is invalid')
    }
    if (!SRI_HASH.test(source.hash)) {
      throw new Error(
        `${source.system}: source hash is not SRI: ${source.hash}`,
      )
    }
    if (source.url === '') {
      throw new Error(`${source.system}: source URL is empty`)
    }
    return {
      hash: source.hash,
      system: source.system,
      url: source.url,
    }
  })
  return { sources, version: value.version }
}

async function fetchReleasePage(
  page: number,
): Promise<readonly GitHubRelease[]> {
  const response = await fetch(
    `${RELEASES_URL}?per_page=${RELEASES_PER_PAGE}&page=${page}`,
    {
      headers: githubHeaders(),
      signal: AbortSignal.timeout(30_000),
    },
  )
  if (!response.ok) {
    throw new Error(
      `GitHub releases returned HTTP ${response.status} ${response.statusText}`,
    )
  }
  return parseReleases(await response.json())
}

async function latestReleaseVersion(): Promise<string> {
  for (let page = 1; page <= MAX_RELEASE_PAGES; page += 1) {
    const releases = await fetchReleasePage(page)
    const version = latestVersion(releases)
    if (version !== null) {
      return version
    }
    if (releases.length < RELEASES_PER_PAGE) {
      break
    }
  }
  throw new Error(`${attributePath()}: could not determine the latest version`)
}

function evaluatePackage(): Evaluation {
  const result = run(
    [
      'nix',
      'eval',
      ...NIX_FLAGS,
      '--impure',
      '--json',
      '--expr',
      EVAL_EXPRESSION,
    ],
    { allowFailure: true },
  )
  if (result.exitCode !== 0) {
    throw new Error(
      `nix eval failed with exit code ${result.exitCode}: ${result.stderr.trim()}`,
    )
  }
  return parseEvaluation(JSON.parse(result.stdout) as unknown)
}

function nixString(value: string): string {
  return `"${value
    .replaceAll('\\', '\\\\')
    .replaceAll('"', '\\"')
    .replaceAll('${', '\\${')
    .replaceAll('\n', '\\n')}"`
}

function prefetchFetchzip(url: string): string {
  const expression = `let
    flake = builtins.getFlake (toString ./.);
    pkgs = import flake.inputs.nixpkgs { system = builtins.currentSystem; };
  in
  pkgs.fetchzip {
    url = ${nixString(url)};
    hash = pkgs.lib.fakeHash;
  }`
  const result = run(
    [
      'nix',
      'build',
      ...NIX_FLAGS,
      '--impure',
      '--no-link',
      '--expr',
      expression,
    ],
    { allowFailure: true },
  )
  const hash = GOT_HASH.exec(`${result.stderr}\n${result.stdout}`)?.[1]
  if (hash === undefined) {
    throw new Error(`could not prefetch ${url}\n${result.stderr.trim()}`)
  }
  return hash
}

async function main(): Promise<void> {
  const attr = attributePath()
  const packageText = await Bun.file(PACKAGE_PATH).text()
  const oldVersion = currentVersion(packageText)
  const evaluated = evaluatePackage()
  if (evaluated.version !== oldVersion) {
    throw new Error(
      `${attr}: evaluated version ${evaluated.version} does not match package.nix`,
    )
  }
  const newVersion = await latestReleaseVersion()
  if (newVersion === oldVersion) {
    console.error(`${attr}: already at the latest version ${newVersion}`)
    return
  }

  const updates: HashUpdate[] = []
  for (const source of evaluated.sources) {
    const needle = `hash = "${source.hash}";`
    if (packageText.split(needle).length !== 2) {
      throw new Error(
        `${attr}: ${source.system} hash is missing or not unique in package.nix`,
      )
    }
    const url = urlAtVersion(source.url, oldVersion, newVersion)
    console.error(`${attr}: prefetch ${source.system} ${url}`)
    const newHash = prefetchFetchzip(url)
    updates.push({
      newHash,
      oldHash: source.hash,
      system: source.system,
    })
  }
  await Bun.write(
    PACKAGE_PATH,
    updatePackageText(packageText, newVersion, updates),
  )
  console.error(`${attr}: ${oldVersion} -> ${newVersion}`)
}

if (import.meta.main) {
  try {
    await main()
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error)
    console.error(`error: ${message}`)
    process.exitCode = 1
  }
}
