import { describe, expect, test } from 'bun:test'
import { join } from 'node:path'
import {
  currentVersion,
  type GitHubRelease,
  latestVersion,
  parseEvaluation,
  parseReleases,
  RELEASE_TAG,
  updatePackageText,
  urlAtVersion,
} from './update.ts'

const REAL_PACKAGE = join(import.meta.dir, 'package.nix')

const TWO_PLATFORMS = `{
  lib,
  mkProtonBinDerivation,
  fetchzip,
}:
mkProtonBinDerivation (finalAttrs: {
  pname = "we-proton-bin";
  version = "we-proton-old";

  variants = {
    "aarch64-linux" = {
      src = fetchzip {
        url = "https://example.invalid/\${finalAttrs.version}/\${finalAttrs.version}-arm64.tar.xz";
        hash = "sha256-BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=";
      };
    };
    "x86_64-linux" = {
      src = fetchzip {
        url = "https://example.invalid/\${finalAttrs.version}/\${finalAttrs.version}.tar.xz";
        hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
      };
    };
  };
})
`

describe('latestVersion', () => {
  test('uses the newest stable release whose tag matches we-proton-*', () => {
    const releases: readonly GitHubRelease[] = [
      { prerelease: true, tag_name: 'we-proton-ge11-99-1' },
      { prerelease: false, tag_name: 'not-we-proton' },
      { prerelease: false, tag_name: 'we-proton-ge11-14-33' },
      { prerelease: false, tag_name: 'we-proton-11.0-14-24' },
    ]
    expect(latestVersion(releases)).toBe('we-proton-ge11-14-33')
  })

  test('returns null when no stable tag matches', () => {
    expect(
      latestVersion([
        { prerelease: true, tag_name: 'we-proton-ge11-1' },
        { prerelease: false, tag_name: 'v1.2.3' },
      ]),
    ).toBeNull()
  })

  test('rejects tags that cannot be written into package.nix', () => {
    expect(RELEASE_TAG.test('we-proton-ge11-14-33')).toBe(true)
    expect(RELEASE_TAG.test('we-proton-"quoted"')).toBe(false)
    expect(
      latestVersion([{ prerelease: false, tag_name: 'we-proton-"quoted"' }]),
    ).toBeNull()
  })
})

describe('parseReleases', () => {
  test('reads tag and prerelease from the GitHub payload', () => {
    expect(
      parseReleases([
        { tag_name: 'we-proton-ge11-14-33', prerelease: false, draft: false },
      ]),
    ).toEqual([{ prerelease: false, tag_name: 'we-proton-ge11-14-33' }])
  })

  test('rejects a payload that is not a list of releases', () => {
    expect(() => parseReleases({ tag_name: 'we-proton-ge11-14-33' })).toThrow(
      /not an array/,
    )
    expect(() => parseReleases([{ tag_name: 1, prerelease: false }])).toThrow(
      /tag_name/,
    )
  })
})

describe('urlAtVersion', () => {
  test('rewrites every copy of the version in a platform URL', () => {
    expect(
      urlAtVersion(
        'https://github.com/SHORiN-KiWATA/we-proton/releases/download/we-proton-old/we-proton-old.tar.xz',
        'we-proton-old',
        'we-proton-new',
      ),
    ).toBe(
      'https://github.com/SHORiN-KiWATA/we-proton/releases/download/we-proton-new/we-proton-new.tar.xz',
    )
    expect(
      urlAtVersion(
        'https://example.invalid/we-proton-old/we-proton-old-arm64.tar.xz',
        'we-proton-old',
        'we-proton-new',
      ),
    ).toBe('https://example.invalid/we-proton-new/we-proton-new-arm64.tar.xz')
  })

  test('refuses a URL that does not contain the version', () => {
    expect(() =>
      urlAtVersion(
        'https://example.invalid/fixed.tar.xz',
        'we-proton-old',
        'we-proton-new',
      ),
    ).toThrow(/does not contain version/)
  })
})

describe('updatePackageText', () => {
  test('updates the version and each platform hash', () => {
    const updated = updatePackageText(TWO_PLATFORMS, 'we-proton-new', [
      {
        newHash: 'sha256-CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC=',
        oldHash: 'sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
        system: 'x86_64-linux',
      },
      {
        newHash: 'sha256-DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD=',
        oldHash: 'sha256-BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=',
        system: 'aarch64-linux',
      },
    ])
    expect(currentVersion(updated)).toBe('we-proton-new')
    expect(updated).toContain(
      'hash = "sha256-CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC=";',
    )
    expect(updated).toContain(
      'hash = "sha256-DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD=";',
    )
    expect(updated).toContain('${finalAttrs.version}-arm64.tar.xz')
    expect(updated).not.toContain('we-proton-old')
  })

  test('rewrites the checked-in package without touching its URL expression', async () => {
    const text = await Bun.file(REAL_PACKAGE).text()
    const version = currentVersion(text)
    const hash = /hash = "([^"]+)";/.exec(text)?.[1]
    if (hash === undefined) {
      throw new Error('package.nix has no hash')
    }
    const updated = updatePackageText(text, 'we-proton-test-1', [
      {
        newHash: 'sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
        oldHash: hash,
        system: 'x86_64-linux',
      },
    ])
    expect(currentVersion(updated)).toBe('we-proton-test-1')
    expect(updated).toContain(
      'hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";',
    )
    expect(updated).not.toContain(`hash = "${hash}";`)
    expect(updated).toContain('${finalAttrs.version}')
    expect(updated).not.toContain(`version = "${version}"`)
  })

  test('refuses a missing, shared, or unchanged hash', () => {
    const update = {
      newHash: 'sha256-CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC=',
      oldHash: 'sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
      system: 'x86_64-linux',
    }
    expect(() =>
      updatePackageText('no version here\n', 'we-proton-new', [update]),
    ).toThrow(/version/)
    expect(() =>
      updatePackageText(TWO_PLATFORMS, 'we-proton-new', [
        update,
        { ...update, system: 'aarch64-linux' },
      ]),
    ).toThrow(/shared/)
    expect(() =>
      updatePackageText(TWO_PLATFORMS, 'we-proton-new', [
        {
          ...update,
          oldHash: 'sha256-ZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZ=',
        },
      ]),
    ).toThrow(/x86_64-linux/)
    expect(() =>
      updatePackageText(TWO_PLATFORMS, 'we-proton-new', [
        { ...update, newHash: update.oldHash },
      ]),
    ).toThrow(/matches the old hash/)
  })
})

describe('parseEvaluation', () => {
  test('accepts one source per platform', () => {
    expect(
      parseEvaluation({
        sources: [
          {
            hash: 'sha256-MGgItZNmCeQo6tjFtWDPVoHQMtqVHFV/fxc12fp3VBo=',
            system: 'x86_64-linux',
            url: 'https://example.invalid/we-proton-ge11-14-33.tar.xz',
          },
        ],
        version: 'we-proton-ge11-14-33',
      }),
    ).toEqual({
      sources: [
        {
          hash: 'sha256-MGgItZNmCeQo6tjFtWDPVoHQMtqVHFV/fxc12fp3VBo=',
          system: 'x86_64-linux',
          url: 'https://example.invalid/we-proton-ge11-14-33.tar.xz',
        },
      ],
      version: 'we-proton-ge11-14-33',
    })
  })

  test('rejects an empty platform list and a non-SRI hash', () => {
    expect(() =>
      parseEvaluation({ sources: [], version: 'we-proton-1' }),
    ).toThrow(/no platforms/)
    expect(() =>
      parseEvaluation({
        sources: [
          {
            hash: 'deadbeef',
            system: 'x86_64-linux',
            url: 'https://example.invalid',
          },
        ],
        version: 'we-proton-1',
      }),
    ).toThrow(/not SRI/)
  })
})
