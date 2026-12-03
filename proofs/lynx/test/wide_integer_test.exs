defmodule GridCodec.Lynx.WideIntegerTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.{I8, I16, I32, I64, U8, U16, U32, U64}

  defp unsigned(input, offset, 1),
    do: {U8.get_value(input, offset, :little), U8.get_value(input, offset, :big)}

  defp unsigned(input, offset, 2),
    do: {U16.get_value(input, offset, :little), U16.get_value(input, offset, :big)}

  defp unsigned(input, offset, 4),
    do: {U32.get_value(input, offset, :little), U32.get_value(input, offset, :big)}

  defp unsigned(input, offset, 8),
    do: {U64.get_value(input, offset, :little), U64.get_value(input, offset, :big)}

  defp signed(input, offset, 1),
    do: {I8.get_value(input, offset, :little), I8.get_value(input, offset, :big)}

  defp signed(input, offset, 2),
    do: {I16.get_value(input, offset, :little), I16.get_value(input, offset, :big)}

  defp signed(input, offset, 4),
    do: {I32.get_value(input, offset, :little), I32.get_value(input, offset, :big)}

  defp signed(input, offset, 8),
    do: {I64.get_value(input, offset, :little), I64.get_value(input, offset, :big)}

  for {width, unsigned_type, signed_type} <- [
        {1, U8, I8},
        {2, U16, I16},
        {4, U32, I32},
        {8, U64, I64}
      ],
      {kind, type} <- [unsigned: unsigned_type, signed: signed_type],
      endian <- [:little, :big] do
    decoder = :"decode_#{kind}_#{endian}"
    raw = Macro.var(:raw, __MODULE__)
    segment = type.decode_pattern_ast(raw, endian)
    value = type.decode_value_ast(raw)

    defp unquote(decoder)(input, offset, unquote(width)) do
      <<_::binary-size(^offset), unquote(segment), _::binary>> = input
      unquote(value)
    end
  end

  defp unsigned_readers(input, offset, width) do
    {unsigned(input, offset, width),
     {decode_unsigned_little(input, offset, width), decode_unsigned_big(input, offset, width)}}
  end

  defp signed_readers(input, offset, width) do
    {signed(input, offset, width),
     {decode_signed_little(input, offset, width), decode_signed_big(input, offset, width)}}
  end

  defp half(1), do: 128
  defp half(2), do: 32_768
  defp half(4), do: 2_147_483_648
  defp half(8), do: 9_223_372_036_854_775_808

  defp little(<<>>), do: 0
  defp little(<<byte, rest::binary>>), do: byte + 256 * little(rest)

  defp big(<<>>, acc), do: acc
  defp big(<<byte, rest::binary>>, acc), do: big(rest, 256 * acc + byte)

  defp unsigned_value(raw, sentinel) do
    if raw == sentinel, do: nil, else: raw
  end

  defp signed_value(raw, boundary) do
    cond do
      raw == boundary -> nil
      raw > boundary -> raw - 2 * boundary
      true -> raw
    end
  end

  defp unsigned_reference(input, offset, width) do
    field = binary_part(input, offset, width)
    sentinel = 2 * half(width) - 1
    {unsigned_value(little(field), sentinel), unsigned_value(big(field, 0), sentinel)}
  end

  defp signed_reference(input, offset, width) do
    field = binary_part(input, offset, width)
    boundary = half(width)
    {signed_value(little(field), boundary), signed_value(big(field, 0), boundary)}
  end

  defp complete_word?(input, offset, width) do
    is_binary(input) and is_integer(offset) and is_integer(width) and offset >= 0 and
      (width == 1 or width == 2 or width == 4 or width == 8) and
      offset + width <= byte_size(input)
  end

  laws "integer readers agree with positional octet arithmetic", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("integer_lean")
    termination_suffix &__MODULE__.little/1, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.big/2, ~LEAN"partial_fixpoint"

    law unsigned_integer_getters_agree_with_wire_arithmetic(input, offset, width),
      requires: complete_word?(input, offset, width),
      expects:
        unsigned_readers(input, offset, width) ===
          {unsigned_reference(input, offset, width), unsigned_reference(input, offset, width)},
      proof: ~LEAN"""
      obtain ⟨bytes, offset, width, rfl, rfl, rfl, supported, fits⟩ :=
        GridCodecProofs.integerInput input offset width requires
      exact GridCodecProofs.read_unsigned_wire bytes offset width supported fits
      """

    law signed_integer_getters_agree_with_twos_complement(input, offset, width),
      requires: complete_word?(input, offset, width),
      expects:
        signed_readers(input, offset, width) ===
          {signed_reference(input, offset, width), signed_reference(input, offset, width)},
      proof: ~LEAN"""
      obtain ⟨bytes, offset, width, rfl, rfl, rfl, supported, fits⟩ :=
        GridCodecProofs.integerInput input offset width requires
      exact GridCodecProofs.read_signed_wire bytes offset width supported fits
      """
  end
end
