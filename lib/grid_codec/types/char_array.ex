defmodule GridCodec.Types.CharArray do
  @moduledoc """
  Macro-based fixed-length character array type.

  Char arrays store strings in a fixed-size buffer, padded with null bytes.
  Unlike variable-length strings, char arrays have a predictable size and
  enable O(1) field access.

  ## Usage

  Define a char array module with a fixed length:

      defmodule MyApp.Types.Symbol do
        use GridCodec.Types.CharArray, length: 8
      end

  Then use it in your codec:

      defmodule MyApp.OrderEvent do
        use GridCodec.Struct

        alias MyApp.Types.Symbol

        defcodec do
          field :order_id, :u64
          field :symbol, Symbol
        end
      end

  ## Encoding/Decoding

  Strings are null-padded to the fixed length:

      # "ABC" → <<65, 66, 67, 0, 0, 0, 0, 0>> (8 bytes)

  Decoding stops at the first null byte:

      # <<65, 66, 67, 0, 0, 0, 0, 0>> → "ABC"

  ## Truncation

  Strings longer than the fixed length are truncated:

      # length: 4
      # "ABCDEFGH" → "ABCD"

  Use `:truncate` option to control this behavior:
  - `:truncate` (default) - silently truncate
  - `:error` - raise on oversized strings

  ## Example

      defmodule MyApp.Types.Code4 do
        use GridCodec.Types.CharArray, length: 4, on_overflow: :error
      end
  """

  @doc """
  Defines a fixed-length char array type module.

  ## Options

  - `:length` - The fixed length in bytes (required)
  - `:on_overflow` - Behavior when string exceeds length
    - `:truncate` (default) - Truncate to fit
    - `:error` - Raise ArgumentError
  - `:schema` - Schema name for `.grid` export placement (optional)

  ## Example

      defmodule MySymbol do
        use GridCodec.Types.CharArray, length: 8
      end
  """
  defmacro __using__(opts) do
    length = Keyword.fetch!(opts, :length)
    on_overflow = Keyword.get(opts, :on_overflow, :truncate)
    schema_name = Keyword.get(opts, :schema)

    unless is_integer(length) and length > 0 do
      raise ArgumentError, ":length must be a positive integer"
    end

    unless on_overflow in [:truncate, :error] do
      raise ArgumentError, ":on_overflow must be :truncate or :error"
    end

    quote do
      unless Module.has_attribute?(__MODULE__, :moduledoc) do
        @moduledoc "GridCodec fixed-length char array (#{unquote(length)} bytes)."
      end

      @behaviour GridCodec.Type

      @char_array_length unquote(length)
      @on_overflow unquote(on_overflow)
      @__schema_name unquote(schema_name)

      @doc false
      def __char_array_meta__ do
        %{length: @char_array_length, schema: @__schema_name}
      end

      @doc """
      Returns the fixed length of this char array.
      """
      @spec length() :: pos_integer()
      def length, do: @char_array_length

      @doc """
      Encodes a string to a fixed-length binary.

      The string is null-padded to the fixed length.
      If the string exceeds the length, behavior depends on `:on_overflow` option.
      """
      @spec encode(String.t() | nil) :: binary()
      def encode(nil), do: unquote(null_ast(length))

      def encode(string) when is_binary(string) do
        unquote(encode_binary_ast(quote(do: string), length, on_overflow))
      end

      @doc """
      Decodes a fixed-length binary to a string.

      Bytes from the first null byte onward are discarded.
      """
      @spec decode(binary()) :: String.t()
      def decode(binary) when byte_size(binary) >= @char_array_length do
        unquote(decode_prefix_ast(quote(do: binary), length))
      end

      # GridCodec.Type callbacks

      @impl GridCodec.Type
      def size, do: @char_array_length

      @impl GridCodec.Type
      def alignment, do: 1

      @impl GridCodec.Type
      def null_value, do: unquote(null_ast(length))

      @impl GridCodec.Type
      def encode_ast(name, _default, _endian, data_var) do
        GridCodec.Types.CharArray.encode_field_ast(
          name,
          data_var,
          @char_array_length,
          @on_overflow
        )
      end

      @impl GridCodec.Type
      def coerce_ast(var) do
        quote do
          case unquote(var) do
            nil ->
              {:ok, nil}

            v when is_binary(v) ->
              {:ok, unquote(GridCodec.Types.CharArray.decode_value_ast(quote(do: v)))}

            v ->
              {:error, "expected string for char array, got: #{inspect(v)}"}
          end
        end
      end

      unquote(
        case on_overflow do
          :truncate ->
            quote do
              @impl GridCodec.Type
              def validate_ast(var, field, mod) do
                type_module = __MODULE__

                quote do
                  case unquote(var) do
                    nil ->
                      :ok

                    v when is_binary(v) ->
                      :ok

                    v ->
                      raise GridCodec.ValidationError.type_mismatch(
                              unquote(mod),
                              unquote(field),
                              unquote(type_module),
                              v,
                              "binary() or nil"
                            )
                  end
                end
              end
            end

          :error ->
            quote do
              @impl GridCodec.Type
              def validate_ast(var, field, mod) do
                len = @char_array_length
                type_module = __MODULE__

                quote do
                  case unquote(var) do
                    nil ->
                      :ok

                    v when is_binary(v) and byte_size(v) <= unquote(len) ->
                      :ok

                    v when is_binary(v) ->
                      raise GridCodec.ValidationError.out_of_range(
                              unquote(mod),
                              unquote(field),
                              unquote(type_module),
                              byte_size(v),
                              "char array length <= #{unquote(len)} bytes"
                            )

                    v ->
                      raise GridCodec.ValidationError.type_mismatch(
                              unquote(mod),
                              unquote(field),
                              unquote(type_module),
                              v,
                              "binary() or nil"
                            )
                  end
                end
              end
            end
        end
      )

      @impl GridCodec.Type
      def decode_pattern_ast(var, _endian) do
        GridCodec.Types.CharArray.decode_pattern_ast(var, @char_array_length)
      end

      @impl GridCodec.Type
      def decode_value_ast(var) do
        GridCodec.Types.CharArray.decode_value_ast(var)
      end

      @impl GridCodec.Type
      def required_field_decode_never_nil?, do: true

      # May return a sub-binary via binary_part/3 — copy: true detaches when needed.
      @impl GridCodec.Type
      def getter_returns_binary?, do: true

      @impl GridCodec.Type
      def getter_ast(offset, _endian, payload_var) do
        GridCodec.Types.CharArray.getter_ast(offset, payload_var, @char_array_length)
      end

      # Generator for property testing
      if Code.ensure_loaded?(StreamData) do
        @impl GridCodec.Type
        def generator do
          StreamData.bind(
            StreamData.integer(0..@char_array_length),
            fn len ->
              StreamData.map(
                StreamData.binary(length: len),
                fn bin ->
                  # Filter out null bytes to avoid confusion in tests
                  bin
                  |> :binary.bin_to_list()
                  |> Enum.filter(&(&1 != 0))
                  |> :binary.list_to_bin()
                end
              )
            end
          )
        end
      end
    end
  end

  @doc false
  def null_ast(width) do
    quote do: <<0::size(unquote(width) * 8)>>
  end

  @doc false
  def encode_binary_ast(binary, width, on_overflow) do
    length = Macro.var(:char_array_byte_length, __MODULE__)

    overflow =
      case on_overflow do
        :truncate ->
          quote do: binary_part(unquote(binary), 0, unquote(width))

        :error ->
          quote do
            message =
              "String length " <>
                Integer.to_string(unquote(length)) <>
                " exceeds char array length " <> Integer.to_string(unquote(width))

            :erlang.error(%ArgumentError{message: message})
          end
      end

    quote do
      unquote(length) = byte_size(unquote(binary))

      cond do
        unquote(length) == unquote(width) ->
          unquote(binary)

        unquote(length) < unquote(width) ->
          padding_size = unquote(width) - unquote(length)
          <<unquote(binary)::binary, 0::size(padding_size * 8)>>

        true ->
          unquote(overflow)
      end
    end
  end

  @doc false
  def encode_field_ast(name, data, width, on_overflow) do
    value = Macro.var(:char_array_value, __MODULE__)

    quote do
      case :maps.get(unquote(name), unquote(data), nil) do
        nil ->
          unquote(null_ast(width))

        unquote(value) when is_binary(unquote(value)) ->
          unquote(encode_binary_ast(value, width, on_overflow))
      end :: binary - size(unquote(width))
    end
  end

  @doc false
  def decode_prefix_ast(binary, width) do
    field = Macro.var(:char_array_field, __MODULE__)

    quote do
      unquote(field) = binary_part(unquote(binary), 0, unquote(width))
      unquote(decode_value_ast(field))
    end
  end

  @doc false
  def decode_pattern_ast(var, width) do
    quote do: unquote(var) :: binary - size(unquote(width))
  end

  @doc false
  def decode_value_ast(var) do
    quote do
      case :binary.match(unquote(var), <<0>>) do
        {0, _} -> ""
        {pos, _} -> binary_part(unquote(var), 0, pos)
        :nomatch -> unquote(var)
      end
    end
  end

  @doc false
  def getter_ast(offset, payload, width) do
    field = Macro.var(:char_array_field, __MODULE__)
    segment = decode_pattern_ast(field, width)

    quote do
      <<_::binary-size(unquote(offset)), unquote(segment), _::binary>> = unquote(payload)
      unquote(decode_value_ast(field))
    end
  end
end
