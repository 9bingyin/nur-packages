import { describe, expect, test } from 'bun:test'
import {
  currentVersion,
  latestVersion,
  updatePackageText,
  urlAtVersion,
} from './update.ts'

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

const LINUX_HASH = {
  newHash: 'sha256-CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC=',
  oldHash: 'sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
  system: 'x86_64-linux',
}

describe('latestVersion', () => {
  test('uses the newest stable release whose tag matches we-proton-*', () => {
    expect(
      latestVersion([
        { prerelease: true, tag_name: 'we-proton-ge11-99-1' },
        { prerelease: false, tag_name: 'not-we-proton' },
        { prerelease: false, tag_name: 'we-proton-ge11-14-33' },
        { prerelease: false, tag_name: 'we-proton-11.0-14-24' },
      ]),
    ).toBe('we-proton-ge11-14-33')
  })

  test('returns null when no stable tag matches', () => {
    expect(
      latestVersion([
        { prerelease: true, tag_name: 'we-proton-ge11-1' },
        { prerelease: false, tag_name: 'v1.2.3' },
      ]),
    ).toBeNull()
  })
})

describe('urlAtVersion', () => {
  test('rewrites every copy of the version, including a platform suffix', () => {
    expect(
      urlAtVersion(
        'https://github.com/SHORiN-KiWATA/we-proton/releases/download/we-proton-old/we-proton-old-arm64.tar.xz',
        'we-proton-old',
        'we-proton-new',
      ),
    ).toBe(
      'https://github.com/SHORiN-KiWATA/we-proton/releases/download/we-proton-new/we-proton-new-arm64.tar.xz',
    )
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
      LINUX_HASH,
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

  test('refuses a version that cannot be written into package.nix', () => {
    expect(() =>
      updatePackageText(TWO_PLATFORMS, 'we-proton-"quoted"', [LINUX_HASH]),
    ).toThrow(/unsafe version/)
  })

  test.each([
    {
      message: /Failed to update we-proton-bin version/,
      name: 'a missing version',
      text: 'no version here\n',
      updates: [LINUX_HASH],
    },
    {
      message: /shared/,
      name: 'a hash shared by two platforms',
      text: TWO_PLATFORMS,
      updates: [LINUX_HASH, { ...LINUX_HASH, system: 'aarch64-linux' }],
    },
    {
      message: /x86_64-linux/,
      name: 'a hash that is not in the file',
      text: TWO_PLATFORMS,
      updates: [
        {
          ...LINUX_HASH,
          oldHash: 'sha256-ZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZ=',
        },
      ],
    },
    {
      message: /matches the old hash/,
      name: 'a hash that did not change',
      text: TWO_PLATFORMS,
      updates: [{ ...LINUX_HASH, newHash: LINUX_HASH.oldHash }],
    },
  ])('refuses $name', ({ message, text, updates }) => {
    expect(() => updatePackageText(text, 'we-proton-new', updates)).toThrow(
      message,
    )
  })
})
