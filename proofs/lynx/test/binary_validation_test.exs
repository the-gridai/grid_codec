defmodule GridCodec.Lynx.BinaryValidationTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.OrderedOctets

  defp decoded(255), do: nil
  defp decoded(value), do: value

  defp observed(:ok), do: :ok
  defp observed({:ok, %OrderedOctets{}}), do: :ok

  defp observed(
         {:error,
          %GridCodec.ValidationError{
            code: code,
            details: %{
              module: module,
              name: name,
              description: description,
              metadata: %{category: category, kind: kind, field: field}
            }
          }}
       ),
       do: {:failure, code, module, name, description, category, kind, field}

  defp expectation(lower, upper) do
    if lower == 255 or upper == 255 or lower <= upper do
      :ok
    else
      {:failure, :invariant_failed, OrderedOctets, :ordered, "expected lower <= :upper",
       :validation, :compare, :lower}
    end
  end

  laws "binary and decoded cross-field comparison", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("binary_validation_lean")

    cutoff &String.Chars.to_string/1
    cutoff &Kernel.Utils.raise/1
    cutoff &Exception.message/1
    cutoff &Exception.normalize/3

    law cross_field_comparison_agrees_for_every_octet_pair_and_suffix(lower, upper, suffix),
      requires:
        is_integer(lower) and lower >= 0 and lower <= 255 and
          is_integer(upper) and upper >= 0 and upper <= 255 and is_binary(suffix),
      ensures:
        (
          record = %OrderedOctets{lower: decoded(lower), upper: decoded(upper)}
          payload = <<lower, upper, suffix::binary>>

          observed(OrderedOctets.validate_struct(record)) === expectation(lower, upper) and
            observed(OrderedOctets.validate_binary(payload, header: false)) ===
              expectation(lower, upper)
        ),
      proof:
        ~LEAN"exact GridCodecProofs.OrderedOctetValidation.agrees lower upper suffix requires"

    law binary_validation_rejects_every_short_comparison_payload(input),
      requires: is_binary(input) and byte_size(input) < 2,
      ensures: OrderedOctets.validate_binary(input, header: false) === {:error, :invalid_binary},
      proof: ~LEAN"exact GridCodecProofs.OrderedOctetValidation.rejectsShort input requires"

    law binary_validation_pads_missing_writer_fields_independently_of_suffix(lower, suffix),
      requires: is_integer(lower) and lower >= 0 and lower <= 255 and is_binary(suffix),
      ensures:
        OrderedOctets.validate_binary(
          <<1::little-16, 506::little-16, 113::little-16, 1::little-16, lower, suffix::binary>>
        ) === :ok,
      proof: ~LEAN"exact GridCodecProofs.OrderedOctetValidation.olderBlock lower suffix requires"
  end
end
