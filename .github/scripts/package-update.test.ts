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
test -z "\${GH_TOKEN:-}\${INTERNET_ARCHIVE_ACCESS_KEY:-}\${INTERNET_ARCHIVE_SECRET_KEY:-}"
test "$GITHUB_TOKEN" = read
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
          GITHUB_TOKEN: 'read',
          INTERNET_ARCHIVE_ACCESS_KEY: 'archive',
          INTERNET_ARCHIVE_SECRET_KEY: 'secret',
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

test('publishes partial updates, repairs stale PRs and skips identical pushes', async () => {
  using temp = mkdtempDisposableSync(join(tmpdir(), 'update-publish-'))
  const cwd = temp.path
  const git = (...args: string[]) => Bun.$`git ${args}`.cwd(cwd).quiet()
  await git('init', '-b', 'main')
  await git('config', 'user.name', 'bot')
  await git('config', 'user.email', 'bot@example.com')
  await git('remote', 'add', 'origin', '.')
  mkdirSync(join(cwd, 'packages/termius'), { recursive: true })
  writeFileSync(join(cwd, 'packages/termius/version'), '1')
  await git('add', '.')
  await git('commit', '-m', 'base')
  const commands = {
    nix: `#!/bin/sh
case "$*" in
  *--json*) echo '{"termius":{"argv":[{"path":"updater"}],"oldVersion":"1","supportedFeatures":["commit"]}}' ;;
  *) printf '%s' "$VERSION" ;;
esac
`,
    updater: `#!/bin/sh
set -eu
test -z "\${GH_TOKEN:-}"
test "$GITHUB_TOKEN" = read
test "$INTERNET_ARCHIVE_ACCESS_KEY" = archive
printf '%s' "$VERSION" > packages/termius/version
printf '[{"commitMessage":"termius: 1 -> %s","updateError":"darwin: HTTP 401"}]' "$VERSION"
`,
    gh: `#!${process.execPath}
if (process.env.GH_TOKEN !== 'write') throw new Error('missing app token')
const args = process.argv.slice(2)
const pr = Bun.file('pr.json')
if (args[1] === 'list') {
  if (await pr.exists()) console.log(await pr.text())
} else {
  if ((await pr.exists()) !== (args[1] === 'edit')) throw new Error('unexpected PR operation')
  await Bun.write(pr, JSON.stringify({number: 42, title: args[args.indexOf('--title')+1], body: args[args.indexOf('--body')+1]}))
}
`,
  }
  for (const [name, content] of Object.entries(commands)) {
    writeFileSync(join(cwd, name), content, { mode: 0o755 })
  }
  const update = async (version: string, date: string) => {
    const summary = join(cwd, 'summary')
    writeFileSync(summary, '')
    const result = Bun.spawnSync(
      [process.execPath, join(import.meta.dir, 'package-update.ts')],
      {
        cwd,
        env: {
          ...process.env,
          BASE_BRANCH: 'main',
          BOT_NAME: 'bot',
          GH_TOKEN: 'write',
          GITHUB_TOKEN: 'read',
          INTERNET_ARCHIVE_ACCESS_KEY: 'archive',
          GITHUB_STEP_SUMMARY: summary,
          GIT_COMMITTER_DATE: date,
          PATH: `${cwd}${delimiter}${process.env.PATH}`,
          SYSTEM: 'x86_64-linux',
          VERSION: version,
        },
      },
    )
    expect(result.exitCode).toBe(1)
    expect(readFileSync(summary, 'utf8'), result.stderr.toString()).toContain(
      'termius: darwin: HTTP 401',
    )
    return (await git('rev-parse', 'update/termius')).text().trim()
  }
  const first = await update('2', '2026-01-01T00:00:00Z')
  writeFileSync(join(cwd, 'unrelated'), 'main')
  await git('add', 'unrelated')
  await git('commit', '-m', 'unrelated change')
  const pr = Bun.file(join(cwd, 'pr.json'))
  const original = await pr.json()
  await Bun.write(pr, JSON.stringify({ number: 42, title: 'stale', body: '' }))
  expect(await update('2', '2026-01-02T00:00:00Z')).toBe(first)
  expect(await pr.json()).toEqual(original)
  expect(await update('3', '2026-01-03T00:00:00Z')).not.toBe(first)
  expect(await pr.json()).toMatchObject({
    title: 'termius: 1 -> 3',
    body: expect.stringContaining('to `3`'),
  })

  writeFileSync(join(cwd, 'packages/termius/version'), '2')
  await git('commit', '-am', 'intermediate version')
  await update('3', '2026-01-04T00:00:00Z')
  expect((await git('rev-parse', 'update/termius^')).text()).toBe(
    (await git('rev-parse', 'main')).text(),
  )

  writeFileSync(
    join(cwd, 'gh'),
    '#!/bin/sh\necho "PR lookup failed" >&2\nexit 1\n',
  )
  await update('4', '2026-01-05T00:00:00Z')
  const summary = readFileSync(join(cwd, 'summary'), 'utf8')
  expect(summary).toContain('PR lookup failed')
  expect(summary).toContain('Failures: 1')
})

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
  ls-remote*) exit 2 ;;
esac
`,
          gh: '#!/bin/sh\nexit 0\n',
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
