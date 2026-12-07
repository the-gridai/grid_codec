defmodule GridCodec.Lynx.CharArrayWriterTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.CharArray

  width = Macro.var(:width, __MODULE__)
  value = Macro.var(:value, __MODULE__)
  data = Macro.var(:data, __MODULE__)
  null = CharArray.null_ast(width)

  for {overflow, direct, field} <- [
        {:truncate, :direct_truncate, :field_truncate},
        {:error, :direct_strict, :field_strict}
      ] do
    encoded_value = CharArray.encode_binary_ast(value, width, overflow)
    encoded_field = CharArray.encode_field_ast(:value, data, width, overflow)

    defp unquote(direct)(nil, unquote(width)), do: unquote(null)

    defp unquote(direct)(unquote(value), unquote(width)) when is_binary(unquote(value)),
      do: unquote(encoded_value)

    defp unquote(field)(unquote(data), unquote(width)), do: <<unquote(encoded_field)>>
  end

  defp truncate(data, width) do
    {direct_truncate(:maps.get(:value, data, nil), width), field_truncate(data, width)}
  end

  defp strict(data, width) do
    {direct_strict(:maps.get(:value, data, nil), width), field_strict(data, width)}
  end

  defp zero_octets(0), do: <<>>
  defp zero_octets(count), do: <<0, zero_octets(count - 1)::binary>>

  defp reference(nil, width), do: zero_octets(width)

  defp reference(value, width) do
    if byte_size(value) < width do
      value <> zero_octets(width - byte_size(value))
    else
      binary_part(value, 0, width)
    end
  end

  defp expected(data, width) do
    wire = reference(:maps.get(:value, data, nil), width)
    {wire, wire}
  end

  defp input?(data, width), do: is_map(data) and is_integer(width) and width > 0
  defp supported?(nil), do: true
  defp supported?(value), do: is_binary(value)
  defp in_range?(nil, _width), do: true
  defp in_range?(value, width), do: is_binary(value) and byte_size(value) <= width

  defp too_long?(value, width), do: is_binary(value) and byte_size(value) > width

  defp direct_outcome(value, width) do
    try do
      {:encoded, direct_strict(value, width)}
    catch
      :error, %ArgumentError{message: message} -> {:argument_error, message}
    end
  end

  defp field_outcome(data, width) do
    try do
      {:encoded, field_strict(data, width)}
    catch
      :error, %ArgumentError{message: message} -> {:argument_error, message}
    end
  end

  defp overflow_outcomes(data, width) do
    {direct_outcome(:maps.get(:value, data, nil), width), field_outcome(data, width)}
  end

  defp overflow_reference(value, width) do
    size = Integer.to_string(byte_size(value))
    limit = Integer.to_string(width)

    error =
      {:argument_error,
       <<"String length ", size::binary, " exceeds char array length ", limit::binary>>}

    {error, error}
  end

  laws "fixed character-array writers", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("char_array_writer_lean")

    termination_suffix &__MODULE__.zero_octets/1, ~LEAN"partial_fixpoint"

    law char_array_truncating_writers_emit_exact_width(data, width),
      requires: input?(data, width) and supported?(:maps.get(:value, data, nil)),
      ensures: truncate(data, width) === expected(data, width),
      proof: ~LEAN"exact GridCodecProofs.CharArrayWriters.truncateWriters data width requires"

    law char_array_strict_writers_pad_every_in_range_field(data, width),
      requires: input?(data, width) and in_range?(:maps.get(:value, data, nil), width),
      ensures: strict(data, width) === expected(data, width),
      proof: ~LEAN"exact GridCodecProofs.CharArrayWriters.strictWriters data width requires"

    law char_array_strict_writers_reject_every_oversized_field(data, width),
      requires: input?(data, width) and too_long?(:maps.get(:value, data, nil), width),
      ensures:
        overflow_outcomes(data, width) === overflow_reference(:maps.get(:value, data, nil), width),
      proof: ~LEAN"exact GridCodecProofs.CharArrayWriters.overflowWriters data width requires"
  end
end
