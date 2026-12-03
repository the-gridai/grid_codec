defmodule GridCodec.Lynx.BitsetTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.Types.{Bits8, Bits16, Bits32, Bits64}

  # Fixtures declare :low at bit 0 and :high at the top bit of each width.
  @widths [
    {1, Bits8, 0x80},
    {2, Bits16, 0x8000},
    {4, Bits32, 0x8000_0000},
    {8, Bits64, 0x8000_0000_0000_0000}
  ]

  defp bit_set?(value, weight), do: rem(div(value, weight), 2) == 1

  defp expected_flags(value, top) do
    low = if bit_set?(value, 1), do: [:low], else: []
    flags = if bit_set?(value, top), do: [:high | low], else: low
    MapSet.new(flags)
  end

  defp from_integers(value) do
    {Bits8.from_integer(value), Bits16.from_integer(value), Bits32.from_integer(value),
     Bits64.from_integer(value)}
  end

  defp expected_from_integers(value) do
    {expected_flags(value, 0x80), expected_flags(value, 0x8000),
     expected_flags(value, 0x8000_0000), expected_flags(value, 0x8000_0000_0000_0000)}
  end

  offset = Macro.var(:offset, __MODULE__)
  wire = Macro.var(:wire, __MODULE__)
  raw = Macro.var(:raw, __MODULE__)
  tail = Macro.var(:tail, __MODULE__)

  for {width, type, top} <- @widths do
    little_getter = type.getter_ast(quote(do: ^unquote(offset)), :little, wire)
    big_getter = type.getter_ast(quote(do: ^unquote(offset)), :big, wire)
    decoded = type.decode_value_ast(raw)
    little = type.decode_pattern_ast(raw, :little)
    big = type.decode_pattern_ast(raw, :big)

    defp getters(unquote(wire), unquote(offset), unquote(width)) do
      {unquote(little_getter), unquote(big_getter)}
    end

    defp top_weight(unquote(width)), do: unquote(top)

    defp decode_field(<<unquote(little), unquote(tail)::binary>>, unquote(width), :little),
      do: {unquote(decoded), unquote(tail)}

    defp decode_field(<<unquote(big), unquote(tail)::binary>>, unquote(width), :big),
      do: {unquote(decoded), unquote(tail)}

    defp decode_word(unquote(wire), unquote(width)), do: unquote(type).decode(unquote(wire))
  end

  defp supported_width?(1), do: true
  defp supported_width?(2), do: true
  defp supported_width?(4), do: true
  defp supported_width?(8), do: true
  defp supported_width?(_), do: false

  defp complete_field?(wire, offset, width) do
    is_binary(wire) and is_integer(offset) and is_integer(width) and
      supported_width?(width) and offset >= 0 and offset + width <= byte_size(wire)
  end

  defp exact_word?(wire, width) do
    is_binary(wire) and is_integer(width) and supported_width?(width) and
      byte_size(wire) == width
  end

  defp expected_getters(wire, offset, width) do
    bits = width * 8
    <<_::binary-size(^offset), low::little-size(^bits), _::binary>> = wire
    <<_::binary-size(^offset), high::big-size(^bits), _::binary>> = wire
    top = top_weight(width)
    {expected_flags(low, top), expected_flags(high, top)}
  end

  defp observed_decoders(wire, width) do
    {decode_field(wire, width, :little), decode_field(wire, width, :big)}
  end

  defp expected_decoders(wire, width) do
    bits = width * 8
    <<low::little-size(^bits), rest::binary>> = wire
    <<high::big-size(^bits), _::binary>> = wire
    top = top_weight(width)
    {{expected_flags(low, top), rest}, {expected_flags(high, top), rest}}
  end

  defp expected_word(wire, width) do
    bits = width * 8
    <<value::little-size(^bits)>> = wire
    expected_flags(value, top_weight(width))
  end

  # Each writer input pairs with the integer it must store: declared flags set
  # their bits, undeclared members are ignored, and nil or a missing key is 0.
  @writer_inputs [
    {[], 0},
    {[:low], 1},
    {[:high], :top},
    {[:low, :high], :both},
    {[:high, :undeclared], :top}
  ]

  data = Macro.var(:data, __MODULE__)

  for {width, type, _top} <- @widths, endian <- [:little, :big] do
    segment = type.encode_ast(:flags, type.null_value(), endian, data)

    defp encode_field(unquote(data), unquote(width), unquote(endian)),
      do: <<unquote(segment)>>
  end

  for {width, type, top} <- @widths do
    bits = width * 8

    field_vectors =
      for endian <- [:little, :big] do
        stored =
          for {_flags, value} <- @writer_inputs do
            integer =
              case value do
                :top -> top
                :both -> top + 1
                other -> other
              end

            case endian do
              :little -> <<integer::little-size(bits)>>
              :big -> <<integer::big-size(bits)>>
            end
          end

        {stored, <<0::size(bits)>>, <<0::size(bits)>>}
      end

    standalone_vectors =
      for {_flags, value} <- @writer_inputs do
        integer =
          case value do
            :top -> top
            :both -> top + 1
            other -> other
          end

        <<integer::little-size(bits)>>
      end

    defp expected_writers(unquote(width)) do
      {unquote(Macro.escape(field_vectors)), unquote(Macro.escape(standalone_vectors)),
       <<0::size(unquote(bits))>>, 0, MapSet.new([])}
    end

    defp observed_writers(unquote(width)) do
      sets =
        Enum.map(unquote(Macro.escape(Enum.map(@writer_inputs, &elem(&1, 0)))), &MapSet.new/1)

      field_vectors =
        for endian <- [:little, :big] do
          {Enum.map(sets, &encode_field(%{flags: &1}, unquote(width), endian)),
           encode_field(%{flags: nil}, unquote(width), endian),
           encode_field(%{}, unquote(width), endian)}
        end

      {field_vectors, Enum.map(sets, &unquote(type).encode/1), unquote(type).encode(nil),
       unquote(type).null_value(), unquote(type).from_integer(unquote(type).null_value())}
    end
  end

  laws "bitset flags", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("bitset_lean")
    # MapSet construction uses a list. Its other Enumerable paths stay unreachable.
    cutoff &Kernel.inspect/1
    cutoff &Enumerable.reduce/3
    cutoff &:lists.seq/3
    cutoff &Enum.reduce_range/5

    termination_suffix &Bits8.encode/1, ~LEAN"""
    termination_by match _0 with
      | .atom "nil" => 1
      | _ => 0
    decreasing_by decide
    """

    termination_suffix &Bits16.encode/1, ~LEAN"""
    termination_by match _0 with
      | .atom "nil" => 1
      | _ => 0
    decreasing_by decide
    """

    termination_suffix &Bits32.encode/1, ~LEAN"""
    termination_by match _0 with
      | .atom "nil" => 1
      | _ => 0
    decreasing_by decide
    """

    termination_suffix &Bits64.encode/1, ~LEAN"""
    termination_by match _0 with
      | .atom "nil" => 1
      | _ => 0
    decreasing_by decide
    """

    law bitset_from_integer_keeps_exactly_the_declared_set_bits(value),
      requires: is_integer(value) and value >= 0,
      expects: from_integers(value) === expected_from_integers(value),
      proof: ~LEAN"exact GridCodecProofs.BitsetFlags.from_integer_law value requires"

    law bitset_getters_read_every_word_in_both_byte_orders(wire, offset, width),
      requires: complete_field?(wire, offset, width),
      expects: getters(wire, offset, width) === expected_getters(wire, offset, width),
      proof: ~LEAN"exact GridCodecProofs.BitsetFlags.getters_law wire offset width requires"

    law bitset_decoders_preserve_every_remainder(wire, width),
      requires: complete_field?(wire, 0, width),
      expects: observed_decoders(wire, width) === expected_decoders(wire, width),
      proof: ~LEAN"exact GridCodecProofs.BitsetFlags.decoders_law wire width requires"

    law bitset_standalone_decode_reads_every_little_endian_word(wire, width),
      requires: exact_word?(wire, width),
      expects: decode_word(wire, width) === expected_word(wire, width),
      proof: ~LEAN"exact GridCodecProofs.BitsetFlags.word_law wire width requires"

    law bitset_writers_store_declared_bits_and_zero_for_absent_values,
      expects:
        observed_writers(1) === expected_writers(1) and
          observed_writers(2) === expected_writers(2) and
          observed_writers(4) === expected_writers(4) and
          observed_writers(8) === expected_writers(8),
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 8
      intro extra
      cbv
      """
  end
end
