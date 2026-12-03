defmodule GridCodec.Lynx.EnumWireTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.Types.{Side, Side16, Side32}

  defp complete?(wire), do: is_binary(wire) and byte_size(wire) > 0

  defp reference(<<octet, tail::binary>>) do
    label =
      case octet do
        1 -> :bid
        2 -> :ask
        255 -> nil
        unknown -> unknown
      end

    {label, tail}
  end

  offset = Macro.var(:offset, __MODULE__)
  wire = Macro.var(:wire, __MODULE__)

  for {width, type} <- [{1, Side}, {2, Side16}, {4, Side32}], endian <- [:little, :big] do
    getter = type.getter_ast(quote(do: ^unquote(offset)), endian, wire)

    defp getters(unquote(wire), unquote(offset), unquote(width), unquote(endian)) do
      {unquote(type).get_value(unquote(wire), unquote(offset), unquote(endian)), unquote(getter)}
    end
  end

  for {width, type} <- [{1, Side}, {2, Side16}, {4, Side32}] do
    raw = Macro.var(:raw, __MODULE__)
    tail = Macro.var(:tail, __MODULE__)
    decoded = type.decode_value_ast(raw)
    little = type.decode_pattern_ast(raw, :little)
    big = type.decode_pattern_ast(raw, :big)

    defp decode_prefix(unquote(wire), unquote(width)), do: unquote(type).decode(unquote(wire))

    defp decode_field(<<unquote(little), unquote(tail)::binary>>, unquote(width), :little),
      do: {unquote(decoded), unquote(tail)}

    defp decode_field(<<unquote(big), unquote(tail)::binary>>, unquote(width), :big),
      do: {unquote(decoded), unquote(tail)}
  end

  defp complete_field?(wire, offset, width) do
    is_binary(wire) and is_integer(offset) and is_integer(width) and
      supported_width?(width) and offset >= 0 and
      offset + width <= byte_size(wire)
  end

  defp supported_width?(1), do: true
  defp supported_width?(2), do: true
  defp supported_width?(4), do: true
  defp supported_width?(_), do: false

  defp expected_label(raw, width) do
    case {raw, width} do
      {255, 1} -> nil
      {65_535, 2} -> nil
      {4_294_967_295, 4} -> nil
      {1, _} -> :bid
      {2, _} -> :ask
      _ -> raw
    end
  end

  defp expected_getters(wire, offset, width) do
    bits = width * 8
    <<_::binary-size(^offset), low::little-size(^bits), _::binary>> = wire
    <<_::binary-size(^offset), high::big-size(^bits), _::binary>> = wire
    low_label = expected_label(low, width)
    high_label = expected_label(high, width)
    {{low_label, low_label}, {high_label, high_label}}
  end

  defp observed_decoders(wire, width) do
    {decode_prefix(wire, width), decode_field(wire, width, :little),
     decode_field(wire, width, :big)}
  end

  defp expected_decoders(wire, width) do
    bits = width * 8
    <<low::little-size(^bits), tail::binary>> = wire
    <<high::big-size(^bits), _::binary>> = wire
    little = {expected_label(low, width), tail}
    {little, little, {expected_label(high, width), tail}}
  end

  laws "generated enum readers", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("enum_lean")

    law enum_side_reader_preserves_every_wire_suffix(wire),
      requires: complete?(wire),
      expects: Side.decode(wire) === reference(wire),
      proof: ~LEAN"exact GridCodecProofs.EnumWire.sideWire wire requires"

    law enum_getters_read_both_byte_orders_at_every_valid_offset(wire, offset, width),
      requires: complete_field?(wire, offset, width),
      expects:
        {getters(wire, offset, width, :little), getters(wire, offset, width, :big)} ===
          expected_getters(wire, offset, width),
      proof: ~LEAN"exact GridCodecProofs.EnumWire.allGetters wire offset width requires"

    law enum_decoders_preserve_remainders_at_all_supported_widths(wire, width),
      requires: complete_field?(wire, 0, width),
      expects: observed_decoders(wire, width) === expected_decoders(wire, width),
      proof: ~LEAN"exact GridCodecProofs.EnumWire.allDecoders wire width requires"
  end
end
