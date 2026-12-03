---
name: release-version
description: Release a new GridCodec version — bump version, update CHANGELOG, run quality checks, verify CI, commit, tag, and push to main. Use when the user asks to release, push a version, cut a release, or ship changes to main.
---

# Release Version — Push a New GridCodec Version

## Pre-Release Checklist

Run these before bumping the version:

```bash
mix format --check-formatted
mix credo --strict
mix compile --warnings-as-errors
mix test
```

**Example app (required — matches CI `Example App Quality`):** the example app is
its own Mix project; root `mix format` / root credo do **not** cover
`example_app/`. Run the same steps CI runs:

```bash
cd example_app && mix deps.get
cd example_app && mix compile --warnings-as-errors
cd example_app && MIX_ENV=test mix compile --warnings-as-errors
cd example_app && mix format --check-formatted
cd example_app && mix credo --strict
cd example_app && mix test
cd example_app && mix dialyzer --force-check
```

**Formal verification (matches CI `Lynx Proofs`):** requires Elixir
1.21.0-rc.0 / OTP 29.0.1 and `elan`. See the formal-verification skill.

```bash
cd proofs/lynx && mix deps.get --only test
cd proofs/lynx && LYNX_CACHE=0 mix test && elixir coverage.exs
```

All must pass with zero issues. If any fail, fix before proceeding.

### SQL compatibility gate

When the release changes any type, group, field option, schema layout, or
`GridCodec.SQL` code, also run:

```bash
mix test test/grid_codec/sql_test.exs test/mix/tasks/gridcodec_sql_test.exs
cd example_app && mix test test/example_app/sql_generation_test.exs
cd example_app && DATABASE_HOST=db MIX_ENV=prod mix run benchmarks/sql_decode_bench.exs
cd example_app && DATABASE_HOST=db mix run priv/sql_decoder_evolution_test.exs
cd example_app && DATABASE_HOST=db mix run priv/sql_offset_regression_test.exs
```

Run `cd example_app && mix run priv/sql_integration_test.exs` when generated SQL
syntax, null handling, group offsets, or variable-tail offsets changed. A
release must either support the new wire feature in typed and JSON decoders or
reject it explicitly and document the limitation.

## Release Steps

### 1. Determine Version Bump

Follow [Semantic Versioning](https://semver.org/):

| Change Type | Bump | Example |
|-------------|------|---------|
| Breaking API change | Major (X.0.0) | Removed public function, changed return type |
| New feature, backward-compatible | Minor (0.X.0) | New type, new option, new module |
| Bug fix, docs, performance | Patch (0.0.X) | Fixed coerce_ast, updated docs |

### 2. Update `mix.exs` Version

```elixir
# In mix.exs, line ~4:
@version "X.Y.Z"
```

### 3. Update CHANGELOG.md

Move `[Unreleased]` entries under a dated version header:

```markdown
## [X.Y.Z] - YYYY-MM-DD

### Added
- ...

### Fixed
- ...
```

Keep an empty `## [Unreleased]` section at the top for future changes.

### 4. Verify Version Consistency

Check that these all match:
- `@version` in `mix.exs`
- Top version entry in `CHANGELOG.md`
- Any version references in `README.md`

### 5. Regenerate .grid Baselines

If any field options, types, or schema metadata changed:

```bash
cd example_app && mix grid_codec.export --output-dir priv/schemas
cd example_app && mix grid_codec.export --check        # verify they match
cd example_app && mix grid_codec.breaking               # should report no issues
```

Use `--syntax N` to target a specific `.grid` format version (defaults to latest).
Commit the regenerated `.grid` files with the release.

### 6. Final Quality Gate

```bash
mix format --check-formatted
mix credo --strict
mix compile --warnings-as-errors
mix test
cd example_app && mix compile --warnings-as-errors
cd example_app && MIX_ENV=test mix compile --warnings-as-errors
cd example_app && mix format --check-formatted
cd example_app && mix credo --strict
cd example_app && mix test
cd example_app && mix dialyzer --force-check
cd example_app && mix run benchmarks/quick_bench.exs
```

### 7. Commit and Tag

Sibling workspaces may not inherit the user's repository-local Git identity.
Never change local or global Git config to work around that. If
`git config --get user.name` / `user.email` are empty:

1. Resolve the authenticated account with
   `gh api user --jq '{login,id,name}'`.
2. Build the GitHub noreply address as
   `<id>+<login>@users.noreply.github.com`.
3. Verify it against recent commits when the repository already has commits
   from that account.
4. Pass the identity only to the commit command:

```bash
GIT_AUTHOR_NAME="<name>" \
GIT_AUTHOR_EMAIL="<id>+<login>@users.noreply.github.com" \
GIT_COMMITTER_NAME="<name>" \
GIT_COMMITTER_EMAIL="<id>+<login>@users.noreply.github.com" \
git commit ...
```

Do not persist these values with `git config`; adjacent repositories can have
different ownership and automation identities.

```bash
git add -A
git commit -m "Release vX.Y.Z

<one-line summary of the release>"

git tag -a vX.Y.Z -m "vX.Y.Z"
```

### 8. Push to Remote

```bash
git push origin main
git push origin vX.Y.Z
```

### 9. Verify CI Passes

After pushing, **wait for CI to complete** and confirm **every** job that runs on
`push` to `main` is green: **Test**, **Code Quality**, **Example App Quality**,
**Dialyzer**, and **Example App Dialyzer**. (`Breaking Change Detection` only
runs on pull requests, so it will show as skipped on direct pushes — that is
expected.)

```bash
# Watch CI status (poll until completed)
gh run list --branch main --limit 1

# If CI fails:
# 1. Check the failure logs: gh run view <run-id> --log-failed
# 2. Fix the issue locally
# 3. Push the fix (do NOT force-push the tag yet)
# 4. Verify CI passes on the new commit
# 5. If the tag needs updating:
#    git tag -d vX.Y.Z
#    git push origin :refs/tags/vX.Y.Z
#    git tag -a vX.Y.Z -m "vX.Y.Z"
#    git push origin vX.Y.Z
```

**CI must be green before considering the release complete.** A red CI means the release is broken for consumers.

### 10. Post-Release

After CI passes:
- Verify the tag appears on GitHub
- If publishing to Hex: `mix hex.publish`
- Update downstream consumer repos to reference the new version

## Common CI Failures

| Failure | Cause | Fix |
|---------|-------|-----|
| `generator/0 is undefined` | Type module compiled before `GridCodec.Generators` | Change `Code.ensure_loaded?(GridCodec.Generators)` to `Code.ensure_loaded?(StreamData)` in the guard |
| `--warnings-as-errors` | Unused variable, unreachable code | Fix the warning in source |
| Format check | Unformatted file | `mix format` then re-commit |
| Example App Quality / format | File under `example_app/` not formatted for that project | `cd example_app && mix format` (root `mix format` may not touch example app paths) |
| Credo strict | Style violation | Fix the issue or add `# credo:disable-for-this-file` if intentional |

## Emergency Hotfix

For critical bug fixes on a released version:

1. Create a branch from the tag: `git checkout -b hotfix/vX.Y.Z vX.Y.Z`
2. Apply the fix
3. Bump patch version
4. Follow steps 2-9 above
5. Merge the hotfix branch back to main

## Version Pinning in Consumers

Consumer `mix.exs` should pin GridCodec:

```elixir
{:grid_codec, git: "git@github.com:the-gridai/grid_codec.git", tag: "vX.Y.Z"}
```

Or for development against latest main:

```elixir
{:grid_codec, git: "git@github.com:the-gridai/grid_codec.git", branch: "main"}
```
