---
name: formal-verification
description: Prove GridCodec behavior with Lynx (Lean 4) under proofs/lynx — run the proof suite, add or repair laws, keep docs/verification-coverage.md honest, and avoid breaking existing proofs when changing lib/. Use when touching code that a Lynx law covers (header, types, compiler-generated encode/decode/getters, groups, typed frames, validation, refinement), when a "Lynx Proofs" CI job fails, or when asked to raise verification coverage.
---

# Formal Verification with Lynx

[Lynx](https://github.com/josevalim/lynx) translates **compiled BEAM code** into
Lean 4 and checks `law`s against it with Lean's kernel. GridCodec's proofs live
in a separate Mix project, `proofs/lynx`, which depends on the library through
`{:grid_codec, path: "../.."}`. A proof is about the code that ships, not a
model of it: any change in `lib/` that alters generated code can break a proof
even when every runtime test passes.

## Toolchain

| Piece | Version | Where it is pinned |
|-------|---------|--------------------|
| Elixir | 1.21.0-rc.0 | CI `lynx.yml` workflow, `proofs/lynx/README.md` |
| Erlang/OTP | 29.0.1 | same |
| Lean | 4.36.0 | `proofs/lynx/lean-toolchain` (install via `elan`) |
| Lynx | `rparcus/lynx` `integration` `ef6fd33…` (main `897f785` + #30, #34–#39) | `proofs/lynx/mix.exs` (`ref:`) |

The library itself still targets Elixir 1.20 (`.tool-versions`, root CI). Only
the proof project needs the release candidate.

## Running

```bash
cd proofs/lynx
export ASDF_ELIXIR_VERSION=1.21.0-rc.0-otp-29
mix deps.get --only test

# Iterate on one group (cached, fast)
mix test test/header_test.exs
mix test test/header_test.exs:<line>

# Audit run — what CI does
LYNX_CACHE=0 mix test && elixir coverage.exs
```

- On failure Lynx writes the translated Lean to `tmp/<TestModule>/<group>/`.
  Read the generated `Elixir/...lean` file to see exactly what Lean is proving
  about your function. `LYNX_DEBUG=lean` keeps that output on success.
- The uncached suite takes about 5 minutes on a fast machine; budget much more
  on CI runners.
- `LYNX_LOCAL=/path/to/lynx` (plus a separate `MIX_BUILD_PATH`) tests against a
  local Lynx checkout. The coverage claims always use the pinned commit.

**Pass criteria:** every law and test passes uncached, and `coverage.exs` exits
cleanly (it raises on an unknown status, a missing or duplicate law reference,
or a change to the 52-contract inventory).

## Project Layout

| Path | Purpose |
|------|---------|
| `proofs/lynx/test/*_test.exs` | `laws` groups: Elixir reference specs (`defp expected_…`), `requires:` domains, `ensures:` equations, `proof:` tactics |
| `proofs/lynx/test/support/*.ex` | Fixture codecs built with the public `use GridCodec.Struct` DSL, so they go through the same compiler paths as consumer codecs (`OctetRecord`, `OrderedOctets`, `RefinedOctet`, `HookedOctet`, …) |
| `proofs/lynx/test/lean/GridCodecProofs.lean` | Shared prelude (`prelude "lean"`): `wireBytes`, `matchInteger_wireLE16/32`, `matchBinary_byte_prefix`, `byteSize_wireBytes`, `binaryPart_wireBytes`, `wire_slice`, `matchTail_wireBytes`, `at_depth` |
| `proofs/lynx/test/*_lean/*.lean` | Per-group postludes (`postlude("header_gate_lean")`) holding the longer Lean proofs a law calls with `exact …` |
| `proofs/lynx/coverage.exs` | Counts the ledger and validates every law reference |
| `docs/verification-coverage.md` | The 52-contract ledger: **Proved**, **Partial**, **Open** |

Start a new proof by copying the closest existing group:

- Byte-level readers and getters: `octet_conformance_test.exs`, `wide_integer_test.exs`
- Writers that emit exact octets: `integer_writer_test.exs`, `char_array_writer_test.exs`
- Error paths with exact messages: `string_errors_test.exs`, `fixed_group_errors_test.exs`
- Quantified header/gate laws with a Lean postlude: `header_test.exs` + `header_gate_lean/`
- Generated validation and lifecycle: `binary_validation_test.exs`, `lifecycle_*_test.exs`

## Writing Laws

1. **State the contract first.** Add or pick its row in
   `docs/verification-coverage.md`. A law earns **Proved** only when its
   `requires:` covers the row's whole stated domain. A fixed example or a strict
   subset is **Partial**.
2. **Write an independent reference** in the test module (`expected_gate/4`,
   `reference_header/1`): byte arithmetic, not a call back into GridCodec.
   A roundtrip alone can pass when encoder and decoder share a bug.
3. **Quantify.** Prefer `is_binary(suffix)` and arbitrary integers over literal
   wire vectors. Every remainder/suffix should be universally quantified.
4. **Prove with the prelude lemmas.** `simp [...]` with the translated function
   names (`«decode_for/4»`, `«__prepare_validation_binary__/2»`) plus
   `matchInteger_*`, `byteSize_wireBytes`, `extract_some`. Case-split with
   `by_cases` on each guard the code branches on.
5. **Mutation-check the law.** Temporarily break the code (`<=` → `<`, swap a
   byte order, drop a padding step), confirm Lean rejects it, then restore.
   A proof that survives a mutant is vacuous.
6. **Update the ledger row** with the exact law names, then run
   `elixir coverage.exs`.

Use `cutoff &Mod.fun/arity` to stop translation at functions whose behavior the
law does not depend on (`Exception.message/1`, `String.Chars.to_string/1`).

### Skip limits no real program can reach

Some OTP behavior needs a term that cannot exist: a binary of 2^60 bytes, a
list near 2^64 elements. Do not spend proof effort, `requires:` bounds or PR
text on it.

- **Reachable means cheap to trigger.** Keep a limit when a small argument
  triggers it: a count of 2^64 passed to `:binary.copy/2`, a 256-character
  atom, a sleep of 2^63 ms. Drop it when only a huge term reaches it.
- **Lynx BIF models:** leave unreachable limits out of the model, as Lynx's
  binary construction and `iolist_to_binary/1` already ignore the maximum
  binary size. Say so in one docstring line. Do not add a hypothesis to the
  public lemma for it.
- **Laws:** do not add `byte_size(x) < 2 ** 60` style bounds. If an existing
  model forces one, prefer fixing the model over carrying the bound.
- **Upstream bugs in unreachable territory** (for example the off-by-one in
  OTP's `binary:copy` size check) get at most one line in notes. They need no
  OTP PR and no mention in a Lynx PR.
- **Rule of thumb:** if the only witness needs more memory than any machine
  has, stop after one sentence and move on.

## Changing Library Code Without Breaking Proofs

Lynx proofs pin the *shape* of compiled code. These changes have broken proofs
in practice:

- **Changing a proved function's arity or adding a default argument.**
  `decode_for/4` → `decode_for/5` with `\\ nil` turned every proof that
  unfolds `«decode_for/4»` into a call through a wrapper. Add a **new function**
  (`decode_for_forward/5`) and leave the proved one byte-for-byte intact.
- **Higher-order stdlib calls in generated hot paths.** `Keyword.take/2`
  inside generated `decode/2` made Lynx translate the whole function as a
  dispatched program (`lynxDispatch : Lynx.Dispatcher`), breaking unrelated
  decoder proofs. Prefer direct `Keyword.get/3` calls, pattern matches, and
  local recursion.
- **Changing literal error messages.** Lean sees a message literal as integer
  segments (`integerSegment (.integer <big-endian bytes>) (.integer <bits>)`).
  If a message changes, update the constants in the postlude; compute them with
  `:binary.decode_unsigned(literal)` and `bit_size(literal)`.
- **Refactoring a private helper the proof unfolds.** Splitting
  `__prepare_validation_binary__/2` into a second helper requires adding the
  new name to the proof's `simp` set.

Aliases inside `quote` are safe: they expand to the full module at compile time,
so the generated code is unchanged.

When a proof breaks, read the Lean error before touching the law: an
`Unknown identifier «fun/N»` or a new `Dispatcher` argument points at a code
shape change; `unsolved goals` usually needs one more `simp` fact or case split.

## Lynx Limitations and Upstream Work

Keep Lynx investigations **local** and out of GridCodec PRs. They live in
`proofs/lynx/issues/<NN-topic>/` (git-excluded via `.git/info/exclude`), each
with a standalone vanilla-Elixir reproduction that does not depend on
GridCodec. Frame missing features as "support to implement", not bugs. When a
limitation blocks a contract, note it as the reason in the ledger row, keep the
row **Partial/Open**, and continue with the next contract.

## CI

`.github/workflows/lynx.yml` (**Lynx Proofs**) runs when `lib/`, `mix.exs`,
`mix.lock`, `proofs/lynx/`, the ledger or the workflow changes. It installs
Elixir 1.21.0-rc.0 / OTP 29.0.1 and `elan`, caches `proofs/lynx/deps`
(including Lynx's built Lean library) and `~/.elan/toolchains`, and runs the
uncached suite in four partitions (`mix test --partitions 4`); partition 1
also runs `coverage.exs`. To reproduce one partition locally, run
`LYNX_CACHE=0 MIX_TEST_PARTITION=2 mix test --partitions 4`.
