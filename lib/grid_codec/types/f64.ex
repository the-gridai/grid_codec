defmodule GridCodec.Types.F64 do
  @moduledoc """
  IEEE 754 double-precision floating-point type.

  Encodes floating-point values in eight bytes with approximately
  15-16 decimal digits of precision.

  ## Examples

      defmodule MyCodec do
        use GridCodec.Struct

        defcodec do
          field :latitude, :f64
          field :longitude, :f64
        end
      end

      MyCodec.encode(%{latitude: 37.7749295, longitude: -122.4194155})

  ## Wire Format

      Offset  Size  Description
      ──────  ────  ───────────
      0       8     IEEE 754 double-precision float

  ## Precision

  Double-precision floats have:
  - 1 sign bit
  - 11 exponent bits
  - 52 mantissa bits

  This provides approximately 15-16 significant decimal digits.

  ## Special Values

  The BEAM has no infinities or NaN, so only finite values (including both
  zeros) round-trip. `nil` (or `:nan`) is written as the quiet NaN `0x7FF8000000000000`,
  and every NaN or infinity on the wire reads back as `nil`.

  ## Common Use Cases

  - **GPS coordinates**: Latitude/longitude requiring high precision
  - **Scientific measurements**: Physics, chemistry calculations
  - **Statistical data**: When intermediate precision matters

  ## Note on Financial Data

  For monetary values, prefer integer types (`:u64`, `:i64`) storing
  the smallest unit (cents, satoshis, etc.) to avoid floating-point
  precision issues.
  """

  @behaviour GridCodec.Type

  @impl true
  def size, do: 8

  @impl true
  def alignment, do: 8

  @impl true
  def null_value, do: :nan

  @impl true
  def encode_ast(field_name, default, endian, data_var) do
    null = null_binary(endian)

    value =
      case endian do
        :little -> quote do: <<v::float-little-64>>
        :big -> quote do: <<v::float-big-64>>
      end

    quote do
      case :maps.get(unquote(field_name), unquote(data_var), unquote(default)) do
        nil -> unquote(null)
        :nan -> unquote(null)
        v -> unquote(value)
      end :: binary - size(8)
    end
  end

  @impl true
  def decode_pattern_ast(var, endian) do
    case endian do
      :little -> quote do: unquote(var) :: unsigned - little - 64
      :big -> quote do: unquote(var) :: unsigned - big - 64
    end
  end

  @impl true
  def decode_value_ast(var) do
    quote do
      unquote(__MODULE__).from_bits(unquote(var))
    end
  end

  @doc """
  The wire bytes written for `nil`: the quiet NaN `0x7FF8000000000000`, in the given byte order.
  """
  @spec null_binary(:little | :big) :: binary()
  def null_binary(:little), do: <<0x7FF8000000000000::unsigned-little-64>>
  def null_binary(:big), do: <<0x7FF8000000000000::unsigned-big-64>>

  @doc """
  Reads a 64-bit IEEE 754 word, already decoded as an unsigned integer in its
  byte order. Finite values become floats. NaN, the null sentinel, and the
  infinities have no BEAM representation and read as `nil`.
  """
  @spec from_bits(non_neg_integer()) :: float() | nil
  def from_bits(bits) do
    case <<bits::unsigned-big-64>> do
      <<value::float-big-64>> -> value
      _ -> nil
    end
  end

  @doc false
  # Kept for code compiled against earlier releases.
  # credo:disable-for-next-line Credo.Check.Warning.OperationOnSameValues
  def maybe_nil(v) when is_float(v) and v != v, do: nil
  def maybe_nil(v), do: v

  @impl true
  def getter_ast(offset, endian, payload_var) do
    case endian do
      :little ->
        quote do
          <<_::binary-size(unquote(offset)), bits::unsigned-little-64, _::binary>> =
            unquote(payload_var)

          unquote(__MODULE__).from_bits(bits)
        end

      :big ->
        quote do
          <<_::binary-size(unquote(offset)), bits::unsigned-big-64, _::binary>> =
            unquote(payload_var)

          unquote(__MODULE__).from_bits(bits)
        end
    end
  end

  @doc """
  Extracts an f64 value from a binary at the given offset, or `nil` for the
  null sentinel and other non-finite values.
  """
  def get_value(binary, offset, endian) when is_binary(binary) do
    case endian do
      :little ->
        <<_::binary-size(^offset), bits::unsigned-little-64, _::binary>> = binary
        from_bits(bits)

      :big ->
        <<_::binary-size(^offset), bits::unsigned-big-64, _::binary>> = binary
        from_bits(bits)
    end
  end

  @impl true
  def compare_values(left, right) do
    cond do
      left == right -> :eq
      left < right -> :lt
      true -> :gt
    end
  end

  @impl true
  def coerce_ast(var) do
    quote do
      case unquote(var) do
        nil ->
          {:ok, nil}

        v when is_float(v) ->
          {:ok, v}

        v when is_integer(v) ->
          {:ok, v * 1.0}

        v when is_binary(v) ->
          case Float.parse(v) do
            {f, ""} -> {:ok, f}
            _ -> {:error, "cannot parse float from #{inspect(v)}"}
          end

        v ->
          {:error, "expected number or string, got #{inspect(v)}"}
      end
    end
  end

  @impl true
  def validate_ast(var, field, mod) do
    quote do
      case unquote(var) do
        nil ->
          :ok

        v when is_number(v) ->
          :ok

        v ->
          raise GridCodec.ValidationError.type_mismatch(
                  unquote(mod),
                  unquote(field),
                  :f64,
                  v,
                  "number or nil"
                )
      end
    end
  end

  if Code.ensure_loaded?(StreamData) do
    @impl true
    def generator, do: GridCodec.Generators.f64()
  end
end
