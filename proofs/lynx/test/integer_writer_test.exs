defmodule GridCodec.Lynx.IntegerWriterTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.Types.{Side, Side16, Side32}
  alias GridCodec.Types.{I8, I16, I32, I64, U8, U16, U32, U64}

  # Compile the exact segment returned by each production type callback.
  for {width, unsigned_type, signed_type} <- [
        {1, U8, I8},
        {2, U16, I16},
        {4, U32, I32},
        {8, U64, I64}
      ],
      {writer, type} <- [unsigned: unsigned_type, signed: signed_type] do
    data = Macro.var(:data, __MODULE__)
    fallback = Macro.var(:fallback, __MODULE__)
    little_segment = type.encode_ast(:value, fallback, :little, data)
    big_segment = type.encode_ast(:value, fallback, :big, data)

    defp unquote(writer)(unquote(data), unquote(fallback), unquote(width)) do
      {<<unquote(little_segment)>>, <<unquote(big_segment)>>}
    end
  end

  for {width, type} <- [{1, Side}, {2, Side16}, {4, Side32}] do
    data = Macro.var(:data, __MODULE__)
    fallback = Macro.var(:fallback, __MODULE__)
    little_segment = type.encode_ast(:value, fallback, :little, data)
    big_segment = type.encode_ast(:value, fallback, :big, data)

    defp enum_writers(unquote(data), unquote(fallback), unquote(width)) do
      selected = :maps.get(:value, unquote(data), unquote(fallback))
      {unquote(type).encode(selected), <<unquote(little_segment)>>, <<unquote(big_segment)>>}
    end
  end

  defp supported_width?(1), do: true
  defp supported_width?(2), do: true
  defp supported_width?(4), do: true
  defp supported_width?(8), do: true
  defp supported_width?(_), do: false

  defp half(1), do: 128
  defp half(2), do: 32_768
  defp half(4), do: 2_147_483_648
  defp half(8), do: 9_223_372_036_854_775_808

  defp valid_value?(nil, _lower, _upper), do: true

  defp valid_value?(value, lower, upper),
    do: is_integer(value) and value >= lower and value <= upper

  defp valid_unsigned_input?(data, fallback, width) do
    is_map(data) and supported_width?(width) and
      valid_value?(:maps.get(:value, data, fallback), 0, 2 * half(width) - 1)
  end

  defp valid_signed_input?(data, fallback, width) do
    is_map(data) and supported_width?(width) and
      valid_value?(:maps.get(:value, data, fallback), -half(width), half(width) - 1)
  end

  defp enum_width?(1), do: true
  defp enum_width?(2), do: true
  defp enum_width?(4), do: true
  defp enum_width?(_), do: false

  defp enum_value?(nil), do: true
  defp enum_value?(:bid), do: true
  defp enum_value?(:ask), do: true
  defp enum_value?(raw), do: is_integer(raw)

  defp valid_enum_input?(data, fallback, width) do
    is_map(data) and enum_width?(width) and enum_value?(:maps.get(:value, data, fallback))
  end

  defp low_first(_value, 0), do: <<>>

  defp low_first(value, width) do
    rest = low_first(:erlang.bsr(value, 8), width - 1)
    <<value::8, rest::binary>>
  end

  defp high_first(_value, 0), do: <<>>

  defp high_first(value, width) do
    rest = high_first(:erlang.bsr(value, 8), width - 1)
    <<rest::binary, value::8>>
  end

  defp reference(data, fallback, width, sentinel) do
    value =
      case :maps.get(:value, data, fallback) do
        nil -> sentinel
        selected -> selected
      end

    {low_first(value, width), high_first(value, width)}
  end

  defp enum_reference(data, fallback, width, sentinel) do
    raw =
      case :maps.get(:value, data, fallback) do
        nil -> sentinel
        :bid -> 1
        :ask -> 2
        value -> value
      end

    little = low_first(raw, width)
    {little, little, high_first(raw, width)}
  end

  laws "integer datatype writers emit positional octets", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("integer_writer_lean")

    cutoff &Kernel.inspect/1
    cutoff &ArgumentError.exception/1
    cutoff &String.Chars.to_string/1
    termination_suffix &__MODULE__.low_first/2, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.high_first/2, ~LEAN"partial_fixpoint"

    law unsigned_integer_writers_emit_positional_octets(data, fallback, width),
      requires: valid_unsigned_input?(data, fallback, width),
      ensures:
        unsigned(data, fallback, width) === reference(data, fallback, width, 2 * half(width) - 1),
      proof: ~LEAN"exact GridCodecProofs.unsignedWriters data fallback width requires"

    law signed_integer_writers_emit_positional_octets(data, fallback, width),
      requires: valid_signed_input?(data, fallback, width),
      ensures: signed(data, fallback, width) === reference(data, fallback, width, -half(width)),
      proof: ~LEAN"exact GridCodecProofs.signedWriters data fallback width requires"

    law enum_writers_emit_positional_octets(data, fallback, width),
      requires: valid_enum_input?(data, fallback, width),
      ensures:
        enum_writers(data, fallback, width) ===
          enum_reference(data, fallback, width, 2 * half(width) - 1),
      proof: ~LEAN"exact GridCodecProofs.enumWriters data fallback width requires"
  end
end
