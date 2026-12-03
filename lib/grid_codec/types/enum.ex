defmodule GridCodec.Types.Enum do
  @moduledoc """
  Enumeration type for fixed-width integer values with named variants.

  Enums provide:
  - Fixed-size encoding (u8, u16, or u32)
  - Named variants with integer values
  - Unknown values preserved (forward compatibility)
  - Null sentinel value support

  ## Defining Enums

  Enums are defined using the `defenum` macro in your codec:

      defmodule OrderSide do
        use GridCodec.Types.Enum, encoding: :u8

        defenum do
          value :buy, 0
          value :sell, 1
        end
      end

  Or use the shorthand with automatic numbering:

      defmodule OrderStatus do
        use GridCodec.Types.Enum, encoding: :u8

        defenum do
          value :pending      # 0
          value :filled       # 1
          value :cancelled    # 2
          value :rejected     # 3
        end
      end

  ## Using in Codecs

      defmodule OrderEvent do
        use GridCodec.Struct

        alias MyApp.Types.OrderSide
        alias MyApp.Types.OrderStatus

        defcodec do
          field :id, :u64
          field :side, OrderSide
          field :status, OrderStatus
        end
      end

  ## Wire Format

  Enums are encoded as their underlying integer type:

  | Encoding | Size | Range |
  |----------|------|-------|
  | `:u8` | 1 byte | 0-254 (255 = null) |
  | `:u16` | 2 bytes | 0-65534 (65535 = null) |
  | `:u32` | 4 bytes | 0-4294967294 (max = null) |

  Declared values must be in the range for the chosen encoding. The `nil`
  label is reserved for the null sentinel.

  ## Unknown Values

  When decoding unknown values, GridCodec returns the raw integer:

      # If wire contains value 5 but only 0-2 are defined
      {:ok, %{status: 5}} = OrderEvent.decode(binary)

  This enables forward compatibility when new enum values are added.

  ## Null Values

  Use the null sentinel to represent "not set":

      OrderSide.encode(nil)   # => <<255>> for u8
      OrderSide.decode(<<255>>) # => nil
  """

  @doc """
  Behavior callbacks for enum types.
  """
  @type known_value() :: atom()
  @type value() :: known_value() | non_neg_integer() | nil
  @type encoded() :: binary()

  @callback values() :: [{atom(), non_neg_integer()}]
  @callback encoding() :: :u8 | :u16 | :u32
  @callback encode(value()) :: encoded()
  @callback decode(encoded()) :: {value(), binary()}
  @callback to_integer(known_value()) :: non_neg_integer()
  @callback to_atom(non_neg_integer()) :: known_value() | non_neg_integer()
  @callback value_docs() :: %{optional(atom()) => String.t()}

  @doc false
  defmacro __using__(opts) do
    encoding = Keyword.get(opts, :encoding, :u8)

    quote do
      unless Module.has_attribute?(__MODULE__, :moduledoc) do
        @moduledoc "GridCodec enum type (#{unquote(encoding)} encoding)."
      end

      @behaviour GridCodec.Type
      @behaviour GridCodec.Types.Enum

      import GridCodec.Types.Enum, only: [defenum: 1, value: 1, value: 2, value: 3]

      Module.register_attribute(__MODULE__, :enum_values, accumulate: true)
      Module.register_attribute(__MODULE__, :enum_value_docs, accumulate: true)
      Module.register_attribute(__MODULE__, :enum_encoding, [])
      Module.put_attribute(__MODULE__, :enum_encoding, unquote(encoding))
      Module.put_attribute(__MODULE__, :enum_next_value, 0)
    end
  end

  @doc """
  Defines the enum values.

  ## Example

      defenum do
        value :pending, 0
        value :active, 1
        value :closed, 2
      end
  """
  defmacro defenum(do: block) do
    quote do
      unquote(block)
      @before_compile GridCodec.Types.Enum
    end
  end

  @doc """
  Defines an enum value with explicit integer.
  """
  defmacro value(name, int) when is_atom(name) and is_integer(int) do
    quote do
      value(unquote(name), unquote(int), [])
    end
  end

  @doc false
  defmacro value(name, opts) when is_atom(name) and is_list(opts) do
    doc = Keyword.get(opts, :doc)

    quote do
      next = Module.get_attribute(__MODULE__, :enum_next_value)
      @enum_values {unquote(name), next}

      if unquote(doc) do
        @enum_value_docs {unquote(name), unquote(doc)}
      end

      Module.put_attribute(__MODULE__, :enum_next_value, next + 1)
    end
  end

  @doc """
  Defines an enum value with explicit integer and metadata.
  """
  defmacro value(name, int, opts)
           when is_atom(name) and is_integer(int) and is_list(opts) do
    doc = Keyword.get(opts, :doc)

    quote do
      @enum_values {unquote(name), unquote(int)}

      if unquote(doc) do
        @enum_value_docs {unquote(name), unquote(doc)}
      end

      Module.put_attribute(__MODULE__, :enum_next_value, unquote(int) + 1)
    end
  end

  @doc """
  Defines an enum value with auto-incremented integer.
  """
  defmacro value(name) when is_atom(name) do
    quote do
      value(unquote(name), [])
    end
  end

  @doc false
  # credo:disable-for-next-line Credo.Check.Refactor.CyclomaticComplexity
  defmacro __before_compile__(env) do
    values = Module.get_attribute(env.module, :enum_values) |> Enum.reverse()
    value_docs = Module.get_attribute(env.module, :enum_value_docs) |> Enum.reverse() |> Map.new()
    encoding = Module.get_attribute(env.module, :enum_encoding)

    {size, null_value, encode_spec, decode_spec} = encoding_specs(encoding)
    validate_declarations!(values, encoding, null_value, env)
    known_type_ast = known_union_ast(values)
    encoded_type_ast = quote(do: <<_::unquote(size * 8)>>)
    known_names = Enum.map(values, fn {name, _} -> name end)
    known_names_doc = Enum.map_join(known_names, ", ", &inspect/1)
    values_section = build_values_section(values, value_docs)

    moduledoc_value =
      case Module.get_attribute(env.module, :moduledoc) do
        {_, false} ->
          false

        {_, existing} when is_binary(existing) and values_section != "" ->
          existing <> "\n\n" <> values_section

        {_, existing} when is_binary(existing) ->
          existing

        _ ->
          nil
      end

    value_doc = """
    Decoded enum value.

    Returns one of:
    - known enum atom (`known()`)
    - unknown raw integer (forward-compatible values)
    - `nil` for the enum null sentinel
    """

    encoded_doc =
      "Fixed-width binary representation for this enum encoding. " <>
        "Encoding: `#{encoding}` (#{size} byte(s), null sentinel #{null_value})."

    encode_spec_little = encode_segment_spec(size, :little)
    encode_spec_big = encode_segment_spec(size, :big)
    get_raw_little_ast = get_raw_value_ast(size, :little)
    get_raw_big_ast = get_raw_value_ast(size, :big)

    # Both callers use the same ordered literal clauses. Keeping them inline
    # lets the BEAM compile dispatch to direct comparisons or jump tables.
    encode_atom_clauses = declaration_clauses(values, :encode)
    decode_int_clauses = declaration_clauses(values, :decode)
    to_int_fn_clauses = function_clauses(:to_integer, encode_atom_clauses)
    to_atom_fn_clauses = function_clauses(:to_atom, decode_int_clauses)

    quote do
      @moduledoc unquote(moduledoc_value)

      @typedoc "Known enum atoms declared in `defenum`: #{unquote(known_names_doc)}."
      @type known() :: unquote(known_type_ast)

      @typedoc unquote(value_doc)
      @type t() :: known() | non_neg_integer() | nil

      @typedoc unquote(encoded_doc)
      @type encoded() :: unquote(encoded_type_ast)

      @impl GridCodec.Types.Enum
      def values, do: unquote(Macro.escape(values))

      @impl GridCodec.Types.Enum
      def value_docs, do: unquote(Macro.escape(value_docs))

      @impl GridCodec.Types.Enum
      def encoding, do: unquote(encoding)

      @impl GridCodec.Type
      def size, do: unquote(size)

      @impl GridCodec.Type
      def alignment, do: unquote(size)

      @impl GridCodec.Type
      def null_value, do: unquote(null_value)

      @impl GridCodec.Types.Enum
      @spec to_integer(known()) :: non_neg_integer()
      unquote_splicing(to_int_fn_clauses)

      def to_integer(name) when is_atom(name) do
        raise ArgumentError, "Unknown enum value: #{inspect(name)}"
      end

      @impl GridCodec.Types.Enum
      @spec to_atom(non_neg_integer()) :: known() | non_neg_integer()
      unquote_splicing(to_atom_fn_clauses)
      def to_atom(int) when is_integer(int), do: int

      @impl GridCodec.Types.Enum
      @spec encode(t()) :: encoded()
      def encode(nil), do: <<unquote(null_value)::unquote(encode_spec)>>

      def encode(name) when is_atom(name) do
        <<to_integer(name)::unquote(encode_spec)>>
      end

      def encode(int) when is_integer(int) do
        <<int::unquote(encode_spec)>>
      end

      @impl GridCodec.Types.Enum
      @spec decode(encoded()) :: {t(), binary()}
      def decode(<<unquote(null_value)::unquote(decode_spec), rest::binary>>) do
        {nil, rest}
      end

      def decode(<<int::unquote(decode_spec), rest::binary>>) do
        {to_atom(int), rest}
      end

      # GridCodec.Type callbacks — fully inlined, no runtime function calls

      @impl GridCodec.Type
      def coerce_ast(var) do
        string_clauses =
          unquote(
            Macro.escape(
              for {atom_name, _int_val} <- values do
                {:->, [], [[Atom.to_string(atom_name)], {:ok, atom_name}]}
              end
            )
          )

        atom_clauses =
          unquote(
            Macro.escape(
              for {atom_name, _int_val} <- values do
                {:->, [], [[atom_name], {:ok, atom_name}]}
              end
            )
          )

        int_to_atom_clauses =
          unquote(
            Macro.escape(
              for {atom_name, int_val} <- values do
                {:->, [], [[int_val], {:ok, atom_name}]}
              end
            )
          )

        nil_clause = {:->, [], [[nil], {:ok, nil}]}

        error_clause =
          {:->, [],
           [
             [{:v, [], nil}],
             {:error,
              {{:., [], [Kernel, :<>]}, [],
               [
                 "invalid enum value: ",
                 {{:., [], [Kernel, :inspect]}, [], [{:v, [], nil}]}
               ]}}
           ]}

        all =
          [nil_clause | string_clauses] ++
            atom_clauses ++ int_to_atom_clauses ++ [error_clause]

        {:case, [], [var, [do: all]]}
      end

      @impl GridCodec.Type
      def validate_ast(var, field_name, codec_module) do
        known_atoms = unquote(Macro.escape(Enum.map(values, fn {k, _} -> k end)))
        encoding_type = unquote(encoding)

        quote do
          case unquote(var) do
            nil ->
              :ok

            v when is_atom(v) and v in unquote(known_atoms) ->
              :ok

            v ->
              raise GridCodec.ValidationError.out_of_range(
                      unquote(codec_module),
                      unquote(field_name),
                      unquote(encoding_type),
                      v,
                      "one of #{inspect(unquote(known_atoms))} or nil"
                    )
          end
        end
      end

      @impl GridCodec.Type
      def encode_ast(field_name, default, endian, data_var) do
        null_val = unquote(null_value)
        atom_clauses = unquote(Macro.escape(encode_atom_clauses))

        encode_spec =
          case endian do
            :little -> unquote(Macro.escape(encode_spec_little))
            :big -> unquote(Macro.escape(encode_spec_big))
          end

        get_ast = quote do: :maps.get(unquote(field_name), unquote(data_var), unquote(default))

        case_ast =
          GridCodec.Types.Enum.encode_case_ast(
            get_ast,
            null_val,
            atom_clauses,
            Macro.var(:__v__, __MODULE__)
          )

        quote do
          unquote(case_ast) :: unquote(encode_spec)
        end
      end

      @impl GridCodec.Type
      def decode_pattern_ast(var, endian) do
        decode_spec =
          case endian do
            :little -> unquote(Macro.escape(encode_spec_little))
            :big -> unquote(Macro.escape(encode_spec_big))
          end

        quote do: unquote(var) :: unquote(decode_spec)
      end

      @impl GridCodec.Type
      def decode_value_ast(var) do
        null = unquote(null_value)
        int_clauses = unquote(Macro.escape(decode_int_clauses))

        GridCodec.Types.Enum.decode_case_ast(
          var,
          null,
          int_clauses,
          Macro.var(:__raw__, __MODULE__)
        )
      end

      @impl GridCodec.Type
      def getter_ast(offset, endian, payload_var) do
        null = unquote(null_value)
        int_clauses = unquote(Macro.escape(decode_int_clauses))

        decode_spec =
          case endian do
            :little -> unquote(Macro.escape(encode_spec_little))
            :big -> unquote(Macro.escape(encode_spec_big))
          end

        case_ast =
          GridCodec.Types.Enum.decode_case_ast(
            quote(do: raw_int),
            null,
            int_clauses,
            Macro.var(:__raw__, __MODULE__)
          )

        quote do
          <<_::binary-size(unquote(offset)), raw_int::unquote(decode_spec), _::binary>> =
            unquote(payload_var)

          unquote(case_ast)
        end
      end

      @impl GridCodec.Type
      def compare_values(left, right) do
        left_int = compare_to_integer(left)
        right_int = compare_to_integer(right)

        cond do
          left_int == right_int -> :eq
          left_int < right_int -> :lt
          true -> :gt
        end
      end

      @doc false
      def get_value(binary, offset, endian) when is_binary(binary) do
        raw =
          case endian do
            :little -> unquote(get_raw_little_ast)
            :big -> unquote(get_raw_big_ast)
          end

        case raw do
          unquote(null_value) -> nil
          v -> to_atom(v)
        end
      end

      defp compare_to_integer(nil), do: unquote(null_value)
      defp compare_to_integer(v) when is_atom(v), do: to_integer(v)
      defp compare_to_integer(v) when is_integer(v), do: v

      if Code.ensure_loaded?(StreamData) do
        @impl GridCodec.Type
        def generator do
          atoms = unquote(Macro.escape(Enum.map(values, fn {k, _v} -> k end)))
          StreamData.member_of(atoms)
        end
      end
    end
  end

  @doc false
  def declaration_clauses([], _direction), do: []

  def declaration_clauses([{name, code} | rest], :encode) do
    [{:->, [], [[name], code]} | declaration_clauses(rest, :encode)]
  end

  def declaration_clauses([{name, code} | rest], :decode) do
    [{:->, [], [[code], name]} | declaration_clauses(rest, :decode)]
  end

  @doc false
  def encode_case_ast(value, null, declarations, fallback_var) do
    nil_clause = {:->, [], [[nil], null]}
    int_guard = {:when, [], [fallback_var, {:is_integer, [], [fallback_var]}]}
    int_clause = {:->, [], [[int_guard], fallback_var]}
    {:case, [], [value, [do: [nil_clause | declarations] ++ [int_clause]]]}
  end

  @doc false
  def decode_case_ast(value, null, declarations, fallback_var) do
    null_clause = {:->, [], [[null], nil]}
    fallback_clause = {:->, [], [[fallback_var], fallback_var]}
    {:case, [], [value, [do: [null_clause | declarations] ++ [fallback_clause]]]}
  end

  defp function_clauses(name, clauses) do
    for {:->, [], [[input], output]} <- clauses do
      quote do
        def unquote(name)(unquote(input)), do: unquote(output)
      end
    end
  end

  defp validate_declarations!(values, encoding, null_value, env) do
    Enum.each(values, fn
      {nil, _value} ->
        raise CompileError,
          file: env.file,
          line: env.line,
          description: "The nil enum label is reserved for the null sentinel"

      {name, value} when value < 0 or value >= null_value ->
        raise CompileError,
          file: env.file,
          line: env.line,
          description:
            "Enum value #{inspect(name)} is #{value}. #{inspect(encoding)} declarations require " <>
              "a value from 0 to #{null_value - 1} because #{null_value} is reserved for null"

      _declaration ->
        :ok
    end)
  end

  # Helper to get encoding specifications
  defp encoding_specs(:u8) do
    {1, 255, quote(do: little - unsigned - 8), quote(do: little - unsigned - 8)}
  end

  defp encoding_specs(:u16) do
    {2, 65_535, quote(do: little - unsigned - 16), quote(do: little - unsigned - 16)}
  end

  defp encoding_specs(:u32) do
    {4, 4_294_967_295, quote(do: little - unsigned - 32), quote(do: little - unsigned - 32)}
  end

  defp known_union_ast(values) do
    values
    |> Enum.map(fn {name, _} -> name end)
    |> case do
      [] ->
        quote(do: atom())

      [single] ->
        single

      [first | rest] ->
        Enum.reduce(rest, first, fn atom, acc ->
          quote(do: unquote(acc) | unquote(atom))
        end)
    end
  end

  defp build_values_section(values, value_docs) do
    entries =
      values
      |> Enum.flat_map(fn {name, int} ->
        case Map.get(value_docs, name) do
          nil -> []
          doc -> ["- `#{name} = #{int}` - #{doc}"]
        end
      end)

    case entries do
      [] -> ""
      _ -> Enum.join(["## Values", ""] ++ entries, "\n")
    end
  end

  defp encode_segment_spec(1, :little), do: quote(do: unsigned - 8)
  defp encode_segment_spec(1, :big), do: quote(do: unsigned - 8)
  defp encode_segment_spec(2, :little), do: quote(do: unsigned - little - 16)
  defp encode_segment_spec(2, :big), do: quote(do: unsigned - big - 16)
  defp encode_segment_spec(4, :little), do: quote(do: unsigned - little - 32)
  defp encode_segment_spec(4, :big), do: quote(do: unsigned - big - 32)

  defp get_raw_value_ast(1, :little) do
    quote do
      <<_::binary-size(^offset), value::unsigned-8, _::binary>> = binary
      value
    end
  end

  defp get_raw_value_ast(1, :big), do: get_raw_value_ast(1, :little)

  defp get_raw_value_ast(2, :little) do
    quote do
      <<_::binary-size(^offset), value::unsigned-little-16, _::binary>> = binary
      value
    end
  end

  defp get_raw_value_ast(2, :big) do
    quote do
      <<_::binary-size(^offset), value::unsigned-big-16, _::binary>> = binary
      value
    end
  end

  defp get_raw_value_ast(4, :little) do
    quote do
      <<_::binary-size(^offset), value::unsigned-little-32, _::binary>> = binary
      value
    end
  end

  defp get_raw_value_ast(4, :big) do
    quote do
      <<_::binary-size(^offset), value::unsigned-big-32, _::binary>> = binary
      value
    end
  end
end
