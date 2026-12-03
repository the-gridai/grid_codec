defmodule GridCodec.Lynx.SchemaWireProof do
  @moduledoc false

  @unsigned [:u8, :u16, :u32, :u64, :bool]
  @signed [:i8, :i16, :i32, :i64]

  def prepare(codec, scope \\ :whole) do
    with mode when mode in ["fixed", "fixed-only"] <- System.get_env("LYNX_SCHEMA_PROOF"),
         {:ok, segments} <- segments(codec, scope) do
      source = render(segments)
      digest = :crypto.hash(:sha256, source) |> Base.encode16(case: :lower)
      dir = Path.join([Mix.Project.build_path(), "schema_wire_proofs", inspect(codec), digest])
      File.mkdir_p!(dir)
      copy("lean/GridCodecProofs.lean", dir)
      copy("integer_lean/WireIntegerBits.lean", dir)
      File.write!(Path.join(dir, "SchemaWireRules.lean"), source)
      {:fixed, dir, mode}
    else
      _ -> :general
    end
  end

  defp copy(file, dir) do
    File.cp!(Path.expand("../" <> file, __DIR__), Path.join(dir, Path.basename(file)))
  end

  def segments(codec, scope \\ :whole) do
    case codec.__schema__() do
      %{var_fields: var, groups: groups, batches: batches, fixed_fields: names, fields: fields}
      when names != [] and (scope == :prefix or (var == [] and groups == [] and batches == [])) ->
        specs = codec.__field_specs__(header: false)

        widths =
          for name <- names do
            {_, type, opts} = List.keyfind(fields, name, 0)
            {wire, offset, endian} = Map.fetch!(specs, name)
            {Keyword.get(opts, :wire_format, type), wire.size(), offset, endian}
          end

        # Support contiguous primitive integer and bool fields in this experiment.
        # A signed or byte-order-specific equation is applied only when its Lean
        # statement matches the actual operation in the translated codec.
        case Enum.reduce_while(widths, {0, []}, fn
               {type, size, offset, endian}, {offset, acc}
               when (type in @unsigned or type in @signed) and size in 1..8 ->
                 {:cont,
                  {offset + size,
                   [{size, type in @signed, size != 1 and endian == :little} | acc]}}

               _, _ ->
                 {:halt, :general}
             end) do
          {size, reversed} ->
            if size == codec.block_length(), do: {:ok, Enum.reverse(reversed)}, else: :general

          :general ->
            :general
        end

      _ ->
        :general
    end
  end

  defp render(segments) do
    # The framed codec also reads unsigned 16-bit little-endian header words.
    rules =
      [{2, false, true} | segments]
      |> Enum.uniq()
      |> Enum.map_join("\n", &read_rule/1)

    """
    module

    public import WireIntegerBits
    import Lean

    @[expose] public section

    namespace GridCodecProofs
    open Lynx Term.Bitstring

    @[cbv_eval] theorem schemaAppend (a b : ByteArray)
        (av : Valid a 0) (bv : Valid b 0) :
        append (.bitstring a 0 av) (.bitstring b 0 bv) =
          .ok (.bitstring ⟨a.data ++ b.data⟩ 0 (valid_aligned _)) := by
      rcases a with ⟨⟨a⟩⟩
      rcases b with ⟨⟨b⟩⟩
      simpa only [Array.toArray_append] using append_bytes a b

    @[cbv_eval] theorem schemaCopy (a : ByteArray) (av : Valid a 0) :
        binarySegment (.bitstring a 0 av) (.atom "all") 8 =
          .ok (.bitstring a 0 av) := binarySegment_aligned a

    #{rules}
    end GridCodecProofs

    macro "schema_wire" : tactic =>
      `(tactic| first | (cbv; done) | rfl)
    """
  end

  defp read_rule({size, signed, little}) do
    bytes = Enum.map(0..(size - 1), &"b#{&1}")
    params = Enum.join(bytes, " ")
    list = Enum.join(bytes, ", ")
    head_tail = Enum.join(bytes ++ ["rest"], " :: ")
    order = if little, do: "littleOctets", else: "bigOctets"
    raw = "#{order} [#{list}]"

    value =
      if signed do
        "if #{raw} ≥ #{Integer.pow(2, size * 8 - 1)} then (#{raw} : Int) - #{Integer.pow(2, size * 8)} else #{raw}"
      else
        raw
      end

    """
    @[cbv_eval] theorem schemaRead_#{size}_#{signed}_#{little} (#{params} : UInt8) (rest : List UInt8)
        (valid : Valid ⟨(#{head_tail}).toArray⟩ 0) :
        matchInteger (.bitstring ⟨(#{head_tail}).toArray⟩ 0 valid)
            (.integer #{size * 8}) 1 #{signed} #{little} =
          some (.integer (#{value}), wireBytes rest) := by
      simpa [wireBytes] using
        (matchInteger_wireOctets [#{list}] rest #{size} rfl #{signed} #{little})
    """
  end

  def proof({:fixed, _dir, "fixed-only"}, fallback), do: %{fallback | source: "cbv; done"}
  def proof({:fixed, _dir, "fixed"}, fallback), do: %{fallback | source: "schema_wire"}
  def proof(:general, fallback), do: fallback

  def directory({:fixed, dir, _mode}, _fallback), do: dir
  def directory(:general, fallback), do: fallback

  def directories({:fixed, dir, _mode}), do: [dir]
  def directories(:general), do: []
end
