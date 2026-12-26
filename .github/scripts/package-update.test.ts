import { describe, expect, test } from 'bun:test'
import {
  mkdirSync,
  mkdtempDisposableSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs'
import { tmpdir } from 'node:os'
import { delimiter, join } from 'node:path'
import { YAML } from 'bun'
import {
  filesAllowed,
  parseUpdateScripts,
  rewritePath,
  updateTitle,
  versionAccepted,
} from './package-update.ts'

describe('update authentication', () => {
  test('separates app writes from read-only GitHub API requests', () => {
    const action: unknown = YAML.parse(
      readFileSync(
        join(import.meta.dir, '../actions/package-update/action.yml'),
        'utf8',
      ),
    )
    expect(action).toMatchObject({
      runs: {
        steps: expect.arrayContaining([
          expect.objectContaining({
            run: './.github/scripts/package-update.ts',
            env: expect.objectContaining({
              GH_TOKEN: '${{ steps.app-token.outputs.token }}',
              GITHUB_TOKEN: '${{ github.token }}',
            }),
          }),
        ]),
      },
    })
  })
})

describe('rewritePath', () => {
  test('maps flake store paths back to the worktree', () => {
    expect(
      rewritePath(
        '/nix/store/source',
        '/tmp/worktree',
        '/nix/store/source/packages/vocat/update.ts',
      ),
    ).toBe('/tmp/worktree/packages/vocat/update.ts')
  })

  test('leaves store tools untouched', () => {
    expect(
      rewritePath(
        '/nix/store/source',
        '/tmp/worktree',
        '/nix/store/nix-update/bin/nix-update',
      ),
    ).toBe('/nix/store/nix-update/bin/nix-update')
  })
})

describe('versionAccepted', () => {
  test('allows nix-update to keep the same version', () => {
    expect(versionAccepted('1.0.0', '1.0.0', [], [])).toBe(true)
  })

  test('requires a custom script to change the version', () => {
    expect(versionAccepted('1.0.0', '1.0.0', ['commit'], [])).toBe(false)
    expect(
      versionAccepted('1.0.0', '1.0.0', ['commit', 'same-version'], [null]),
    ).toBe(false)
    expect(
      versionAccepted(
        '1.0.0',
        '1.0.0',
        ['commit', 'same-version'],
        ['vocat: refresh'],
      ),
    ).toBe(true)
  })
})

describe('updateTitle', () => {
  test('prefers the script commit message', () => {
    expect(updateTitle('sparkle', '1', '2', ['sparkle: 1 -> 2'])).toBe(
      'sparkle: 1 -> 2',
    )
  })
})

describe('filesAllowed', () => {
  test('rejects files outside the package directory', () => {
    expect(
      filesAllowed('vocat', [
        {
          newMode: '100644',
          oldMode: '100644',
          path: 'flake.lock',
          status: 'M',
        },
      ]),
    ).toMatch(/outside/)
  })
})

describe('parseUpdateScripts', () => {
  test('skips packages without an update script', () => {
    expect(parseUpdateScripts({ vocat: null }).get('vocat')).toBeNull()
  })

  test('keeps the derivation context of a nix-update command', () => {
    const script = parseUpdateScripts({
      surge: {
        argv: [
          {
            drvPaths: ['/nix/store/nix-update.drv'],
            path: '/nix/store/nix-update/bin/nix-update',
          },
          { drvPaths: [], path: '--version-regex=^v(.+)$' },
        ],
        attrPath: 'surge',
        name: 'surge-0.12.4',
        oldVersion: '0.12.4',
        pname: 'surge',
        sourceRoot: '/nix/store/source',
        supportedFeatures: [],
      },
    }).get('surge')
    expect(script?.argv[0]?.drvPaths).toEqual(['/nix/store/nix-update.drv'])
    expect(script?.supportedFeatures).toEqual([])
  })
})

test.each(['dirty', 'locked'])(
  'isolates the next package after a failed update leaves a %s worktree',
  async (state) => {
    using temp = mkdtempDisposableSync(join(tmpdir(), 'update-isolation-'))
    const cwd = temp.path
    const git = (...args: string[]) => Bun.$`git ${args}`.cwd(cwd).quiet()
    await git('init', '-b', 'main')
    await git('remote', 'add', 'origin', '.')
    writeFileSync(join(cwd, '.gitignore'), 'ignored\n')
    writeFileSync(join(cwd, 'tracked'), 'base')
    await git('add', '.')
    await git(
      '-c',
      'user.name=bot',
      '-c',
      'user.email=bot@example.com',
      'commit',
      '-m',
      'base',
    )
    writeFileSync(join(cwd, 'tracked'), 'local')
    writeFileSync(
      join(cwd, 'nix'),
      `#!/bin/sh
printf '%s' '{"first":{"argv":[{"path":"update-test"}]},"second":{"argv":[{"path":"update-test"}]}}'
`,
      { mode: 0o755 },
    )
    writeFileSync(
      join(cwd, 'update-test'),
      `#!/bin/sh
set -eu
if [ "$UPDATE_NIX_ATTR_PATH" = first ]; then
  pwd > "$TEST_DIR/first"
  echo changed > tracked
  git add tracked
  touch ignored untracked
  if [ "$TEST_STATE" = locked ]; then
    touch "$(git rev-parse --git-path index.lock)"
  fi
  exit 1
fi
if [ "$TEST_STATE" = dirty ]; then
  test "$(pwd)" = "$(cat "$TEST_DIR/first")"
fi
test ! -e "$(git rev-parse --git-path index.lock)"
test "$(cat tracked)" = base
test ! -e ignored
test ! -e untracked
`,
      { mode: 0o755 },
    )
    const result = Bun.spawnSync(
      [process.execPath, join(import.meta.dir, 'package-update.ts')],
      {
        cwd,
        env: {
          ...process.env,
          BASE_BRANCH: 'main',
          BOT_NAME: 'bot',
          GH_TOKEN: 'test-token',
          GITHUB_STEP_SUMMARY: join(cwd, 'summary'),
          PATH: `${cwd}${delimiter}${process.env.PATH}`,
          SYSTEM: 'x86_64-linux',
          TEST_DIR: cwd,
          TEST_STATE: state,
        },
      },
    )
    expect(result.exitCode).toBe(1)
    expect(result.stdout.toString()).toContain('second is already up to date')
    expect(readFileSync(join(cwd, 'summary'), 'utf8')).toContain('Failures: 1')
    expect(readFileSync(join(cwd, 'tracked'), 'utf8')).toBe('local')
    expect(
      (await git('worktree', 'list')).text().trim().split('\n'),
    ).toHaveLength(1)
  },
)

describe('Nix logs', () => {
  test.each([0, 9])(
    'keeps logs visible when realisation exits %i',
    (exitCode) => {
      const directory = mkdtempSync(join(tmpdir(), 'update-logs-'))
      const bin = join(directory, 'bin')
      mkdirSync(bin)
      try {
        const commands = {
          git: `#!/bin/sh
case "$*" in
  'worktree add '*) mkdir "$4" ;;
  *rev-parse*) echo base ;;
  *"diff --raw"*) printf ':100644 100644 0000000 1111111 M\\0packages/test/package.nix\\0' ;;
  fetch*refs/heads/*) exit 1 ;;
esac
`,
          gh: '#!/bin/sh\necho 1\n',
          nix: `#!${process.execPath}
if (!process.argv.includes('--print-build-logs')) throw new Error('missing build logs flag')
if (process.argv.includes('--json')) {
  console.error('discovery log')
  console.log(process.env.TEST_UPDATE_SCRIPT)
} else {
  console.error('version log')
  console.log('2.0.0')
}
`,
          'nix-store': `#!/bin/sh
echo 'realisation log' >&2
exit ${exitCode}
`,
          'test-updater': '#!/bin/sh\nexit 0\n',
        }
        for (const [name, content] of Object.entries(commands)) {
          writeFileSync(join(bin, name), content, { mode: 0o755 })
        }
        const result = Bun.spawnSync(
          [process.execPath, join(import.meta.dir, 'package-update.ts')],
          {
            cwd: directory,
            env: {
              ...process.env,
              BOT_NAME: 'update[bot]',
              GH_TOKEN: 'test-token',
              GITHUB_STEP_SUMMARY: join(directory, 'summary'),
              PACKAGES: '',
              PATH: `${bin}:${process.env.PATH ?? ''}`,
              SYSTEM: 'x86_64-linux',
              TEST_UPDATE_SCRIPT: JSON.stringify({
                test: {
                  argv: [
                    { path: 'test-updater', drvPaths: ['/nix/store/test.drv'] },
                  ],
                  attrPath: 'test',
                  name: 'test-1.0.0',
                  oldVersion: '1.0.0',
                  pname: 'test',
                  sourceRoot: directory,
                  supportedFeatures: [],
                },
              }),
            },
          },
        )
        const stderr = result.stderr.toString()
        expect(result.exitCode, stderr).toBe(exitCode === 0 ? 0 : 1)
        expect(stderr).toContain('discovery log')
        expect(stderr).toContain('realisation log')
        if (exitCode === 0) {
          expect(stderr).toContain('version log')
          expect(result.stdout.toString()).toContain('test: 1.0.0 -> 2.0.0')
        } else {
          expect(stderr).toContain(
            'nix-store --realise /nix/store/test.drv failed',
          )
        }
      } finally {
        rmSync(directory, { recursive: true, force: true })
      }
    },
  )
})
