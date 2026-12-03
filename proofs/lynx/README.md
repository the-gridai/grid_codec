# GridCodec Lynx verification

Lynx translates the compiled GridCodec functions and checks the properties
declared in `test/*_test.exs` with Lean's kernel. The fixtures under
`test/support/` use the public GridCodec DSL so their generated functions and
inlined getters follow the same compiler paths as consumer codecs.

## Run the suite

The suite pins Lynx at `5e07604526ee40fbf63437b405a4a0f6f7053a40` on
`rparcus/lynx` branch `integration`. That is Lynx main `897f785` with
josevalim/lynx#30 and #34–#38 merged, plus the `:binary.copy/1,2` model
from the fork's `binary-copy` branch. The proofs rely on those changes,
for example `matchBinary_eq_bitwise`, the `list_to_tuple/1` model and
`Erlang.binary.copy_binary`. Move the pin back to josevalim/lynx once they land. Use Elixir 1.21.0-rc.0 and OTP 29.0.1 for the recorded run. Install Elan and
put `lake` on `PATH`. The proof project's `lean-toolchain` pins Lean 4.36.0.
[Lynx commit](https://github.com/rparcus/lynx/commit/5e07604526ee40fbf63437b405a4a0f6f7053a40) · [Elan](https://github.com/leanprover/elan)

```sh
cd proofs/lynx
export ASDF_ELIXIR_VERSION=1.21.0-rc.0-otp-29
mix deps.get --only test
LYNX_CACHE=0 mix test && elixir coverage.exs
```

During a proof edit, run the affected group with caching enabled. Lynx writes
translated Lean under `tmp/` on failure. Use `LYNX_DEBUG=lean` when you also
need that output on success. Use `LYNX_CACHE=0` for an uncached audit.

```sh
LEAN_NUM_THREADS=2 mix test test/header_test.exs:<line>
```

`mix test --only laws` runs the Lean checks. Keep related laws in one group
when their Lean options, prelude, postlude and cutoffs agree. In a Lean proof,
`have ⟨first, second, slice⟩ := wire_slice bytes, offset, width` supplies the
two bit-syntax match equations and the equivalent `binary_part/3` equation
for a bounded byte window. The fixed-group indexing laws show how to use it.

A local Lynx checkout can be tested by setting `LYNX_LOCAL=/path/to/lynx`
and a separate `MIX_BUILD_PATH`. The coverage inventory uses the pinned
main checkout.

All laws use Lynx's default kernel trust. The tests with parameters state the
input domain in `requires:`. A law with literal inputs checks its specific wire
vector. The [coverage inventory](../../docs/verification-coverage.md) specifies
the counted contracts.
