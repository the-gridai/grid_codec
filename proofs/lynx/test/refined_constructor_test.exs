defmodule GridCodec.Lynx.RefinedConstructorTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.{ConstructedRefinedOctet, LowOctet}

  defp observed({:ok, %ConstructedRefinedOctet{value: value, cache: cache}}),
    do: {:ok, value, cache}

  defp observed(
         {:error,
          %GridCodec.ValidationError{
            code: code,
            details: %{module: module, field: field, type: type, value: value, description: why}
          }}
       ),
       do: {code, module, field, type, value, why}

  # The record the update law starts from. A named helper lets the proofs take
  # it from the translation instead of restating its map.
  defp existing(cache), do: %ConstructedRefinedOctet{value: 7, cache: cache}

  defp reference(value, cache) do
    if is_integer(value) and value >= 128 do
      {:cast_error, ConstructedRefinedOctet, :value, LowOctet, value, "must be below 128"}
    else
      {:ok, value, cache}
    end
  end

  laws "refined public construction", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("refined_constructor_lean")

    cutoff_impls(Enumerable, except: [List, Map])
    cutoff &String.Chars.to_string/1
    cutoff &Kernel.inspect/1
    cutoff &Kernel.inspect/2
    cutoff &ArgumentError.exception/1
    cutoff &Kernel.Utils.raise/1
    cutoff &Exception.message/1
    cutoff &Exception.normalize/3
    cutoff &IO.warn/1
    cutoff &Integer.parse/1
    cutoff &:erlang.binary_to_existing_atom/1
    cutoff &:lists.seq/3
    cutoff &Range.size/1
    cutoff &Enum.map_range/4
    cutoff &Enum.reduce_range/5

    law refined_new_checks_octets_and_initializes_the_virtual_default(value),
      requires: is_nil(value) or (is_integer(value) and value >= 0 and value <= 255),
      expects:
        observed(ConstructedRefinedOctet.new(%{value: value})) === reference(value, :cold) and
          observed(ConstructedRefinedOctet.new(%{"value" => value})) === reference(value, :cold) and
          observed(ConstructedRefinedOctet.new(value: value)) === reference(value, :cold),
      proof: ~LEAN"exact GridCodecProofs.RefinedConstructors.new_law value requires"

    law refined_update_checks_octets_and_preserves_runtime_virtuals(value, cache),
      requires: is_nil(value) or (is_integer(value) and value >= 0 and value <= 255),
      expects:
        (
          existing = existing(cache)

          observed(ConstructedRefinedOctet.update(existing, %{value: value})) ===
            reference(value, cache) and
            observed(ConstructedRefinedOctet.update(existing, %{"value" => value})) ===
              reference(value, cache) and
            observed(ConstructedRefinedOctet.update(existing, value: value)) ===
              reference(value, cache)
        ),
      proof: ~LEAN"exact GridCodecProofs.RefinedConstructors.update_law value cache requires"
  end
end
