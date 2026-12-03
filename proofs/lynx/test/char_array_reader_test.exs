defmodule GridCodec.Lynx.CharArrayReaderTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.CharArray

  input = Macro.var(:input, __MODULE__)
  offset = Macro.var(:offset, __MODULE__)
  width = Macro.var(:width, __MODULE__)
  decoder = CharArray.decode_prefix_ast(input, width)
  getter = CharArray.getter_ast({:^, [], [offset]}, input, {:^, [], [width]})

  defp decode(unquote(input), unquote(width)), do: unquote(decoder)
  defp get(unquote(input), unquote(offset), unquote(width)), do: unquote(getter)

  defp prefix_size(<<>>, count), do: count

  defp prefix_size(<<byte, rest::binary>>, count) do
    if byte == 0, do: count, else: prefix_size(rest, count + 1)
  end

  defp reference(input, offset, width) do
    field = binary_part(input, offset, width)
    binary_part(field, 0, prefix_size(field, 0))
  end

  defp complete_field?(input, offset, width) do
    is_binary(input) and is_integer(offset) and is_integer(width) and offset >= 0 and
      width > 0 and offset + width <= byte_size(input)
  end

  laws "fixed character arrays stop at the first NUL in the selected field" do
    prelude "lean"
    postlude("char_array_reader_lean")
    termination_suffix &__MODULE__.prefix_size/2, ~LEAN"partial_fixpoint"

    law char_array_decoders_stop_at_first_nul(input, width),
      requires: complete_field?(input, 0, width),
      expects: decode(input, width) === reference(input, 0, width),
      proof: ~LEAN"""
      obtain ⟨bytes, offset, size, rfl, zero, rfl, fits⟩ :=
        GridCodecProofs.CharArrayReaders.completeField input (.integer 0) width requires
      have atStart : offset = 0 := by simpa using zero.symm
      subst offset
      exact GridCodecProofs.CharArrayReaders.decoderWire bytes size (by simpa using fits)
      """

    law char_array_getters_stop_at_first_nul(input, offset, width),
      requires: complete_field?(input, offset, width),
      expects: get(input, offset, width) === reference(input, offset, width),
      proof: ~LEAN"""
      obtain ⟨bytes, start, size, rfl, rfl, rfl, fits⟩ :=
        GridCodecProofs.CharArrayReaders.completeField input offset width requires
      exact GridCodecProofs.CharArrayReaders.getterWire bytes start size fits
      """
  end
end
