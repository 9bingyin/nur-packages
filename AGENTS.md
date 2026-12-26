# AGENTS.md

Follow nixpkgs conventions and best practices wherever possible.

## Metadata

Keep `meta.description` as close to upstream’s wording as nixpkgs style allows.

Use `lib.platforms` to list only the systems the package builds on. Reference maintainers through `lib.maintainers`.

## Updates

Set `passthru.updateScript` for packages with upstream releases. Use `nix-update-script` for version and hash bumps.

For custom updates, use Bash (`update.sh`) for simple scripts and TypeScript with Bun (`update.ts`) for complex ones. Make both executable. Start `update.ts` with:

```ts
#!/usr/bin/env nix
/*
#! nix shell --inputs-from . nixpkgs#bun --command bun
*/
```

Update scripts may change only files under `packages/<name>/`. Leave commits, pushes, and pull requests to CI.

## Workflows

Keep workflow, job, action, and step names short. Use a noun (`Token`), a verb (`Build`), or a noun followed by a verb (`Package Update`). Name matrix jobs after the Nix system.

Pin third-party actions to a full commit SHA and note the version in a comment.
