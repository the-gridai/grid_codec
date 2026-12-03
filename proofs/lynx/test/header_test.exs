defmodule GridCodec.Lynx.HeaderTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Header

  @header <<0x34, 0x12, 0x78, 0x56, 0xBC, 0x9A, 0xF0, 0xDE>>

  defp observed_header(input), do: describe_header(Header.decode(input))

  defp describe_header(result) do
    case result do
      {:ok, %{block_length: block, template_id: template, schema_id: schema, version: version},
       rest} ->
        {:ok, block, template, schema, version, rest}

      other ->
        other
    end
  end

  defp reference_header(<<a, b, c, d, e, f, g, h, rest::binary>>) do
    {:ok, a + 256 * b, c + 256 * d, e + 256 * f, g + 256 * h, rest}
  end

  defp expected_gate(input, _template, _schema, _version) when byte_size(input) < 8,
    do: {:error, {:insufficient_data, byte_size(input), 8}}

  defp expected_gate(input, template, schema, max_version) do
    case reference_header(input) do
      {:ok, _, ^template, ^schema, version, _} = frame when version <= max_version ->
        frame

      {:ok, _, ^template, ^schema, version, _} ->
        {:error, {:version_too_new, version, max_version}}

      {:ok, _, ^template, actual_schema, _, _} ->
        {:error, {:schema_id_mismatch, actual_schema, schema}}

      {:ok, _, actual_template, _, _, _} ->
        {:error, {:template_id_mismatch, actual_template, template}}
    end
  end

  defp expected_forward_gate(input, _template, _schema, _version, _reader_block)
       when byte_size(input) < 8,
       do: {:error, {:insufficient_data, byte_size(input), 8}}

  defp expected_forward_gate(input, template, schema, max_version, reader_block) do
    case reference_header(input) do
      {:ok, _, ^template, ^schema, version, _} = frame when version <= max_version ->
        frame

      {:ok, block, ^template, ^schema, _, _} = frame when block > reader_block ->
        frame

      {:ok, _, ^template, ^schema, version, _} ->
        {:error, {:version_too_new, version, max_version}}

      {:ok, _, ^template, actual_schema, _, _} ->
        {:error, {:schema_id_mismatch, actual_schema, schema}}

      {:ok, _, actual_template, _, _, _} ->
        {:error, {:template_id_mismatch, actual_template, template}}
    end
  end

  defp reference_template(<<_block::binary-size(2), low, high, _rest::binary>>) do
    {:ok, low + 256 * high}
  end

  defp u16?(value), do: is_integer(value) and value >= 0 and value <= 65_535

  defp valid_header_options?(opts) do
    u16?(Keyword.fetch!(opts, :block_length)) and
      u16?(Keyword.fetch!(opts, :template_id)) and
      u16?(Keyword.get(opts, :schema_id, 0)) and
      u16?(Keyword.get(opts, :version, 1))
  end

  defp reference_encode(opts) do
    block = Keyword.fetch!(opts, :block_length)
    template = Keyword.fetch!(opts, :template_id)
    schema = Keyword.get(opts, :schema_id, 0)
    version = Keyword.get(opts, :version, 1)

    <<
      rem(block, 256),
      div(block, 256),
      rem(template, 256),
      div(template, 256),
      rem(schema, 256),
      div(schema, 256),
      rem(version, 256),
      div(version, 256)
    >>
  end

  laws "all valid header options", options: [maxRecDepth: 8192] do
    prelude "lean"
    cutoff &KeyError.exception/1

    law encodes_every_valid_header_from_options(opts),
      requires: valid_header_options?(opts),
      expects: Header.encode(opts) === reference_encode(opts),
      proof: ~LEAN"""
      simp only [«encodes_every_valid_header_from_options:requires/1», «valid_header_options?/1»,
        «encodes_every_valid_header_from_options:ensures/1», «reference_encode/1», Elixir.GridCodec.Header.«encode/1»] at requires ⊢
      generalize Elixir.Keyword.«fetch!/2» opts (.atom "block_length") = getBlock at requires ⊢
      generalize Elixir.Keyword.«fetch!/2» opts (.atom "template_id") = getTemplate at requires ⊢
      generalize Elixir.Keyword.«get/3» opts (.atom "schema_id") (.integer 0) = getSchema at requires ⊢
      generalize Elixir.Keyword.«get/3» opts (.atom "version") (.integer 1) = getVersion at requires ⊢
      cases getBlock <;> simp at requires ⊢
      rename_i block
      try simp only [«u16?/1»] at requires
      cases block <;> simp [Erlang.erlang.«is_integer/1»] at requires
      rename_i block
      cases getTemplate <;> simp at requires ⊢
      rename_i template
      try simp only [«u16?/1»] at requires
      cases template <;> simp at requires
      rename_i template
      cases getSchema <;> simp at requires ⊢
      rename_i schema
      try simp only [«u16?/1»] at requires
      cases schema <;> simp at requires
      rename_i schema
      cases getVersion <;> simp at requires ⊢
      rename_i version
      try simp only [«u16?/1»] at requires
      cases version <;> simp at requires
      rename_i version
      obtain ⟨⟨⟨⟨blockValid, _⟩, ⟨templateValid, _⟩⟩, ⟨schemaValid, _⟩⟩, ⟨versionValid, _⟩⟩ := requires
      simp [blockValid, templateValid, schemaValid, versionValid,
        Int.tmod_eq_emod_of_nonneg, Int.tdiv_eq_ediv_of_nonneg,
        Except.bind, Lynx.Term.Bitstring.integerSegment, GridCodecProofs.integerBits_wireLE16,
        Lynx.Term.Bitstring.append_bits, List.append_assoc, Erlang.erlang.«=:=/2»]
      """
  end

  laws "all header bytes", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("header_gate_lean")

    law decodes_every_header_and_leaves_the_exact_suffix(input),
      requires: is_binary(input) and byte_size(input) >= 8,
      expects: observed_header(input) === reference_header(input),
      proof: ~LEAN"""
      cases input <;>
        simp [«decodes_every_header_and_leaves_the_exact_suffix:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i bytes last valid
      by_cases aligned : last = 0
      · subst last
        have enough : (8 : Int) ≤ bytes.size := by
          simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
        rcases bytes with ⟨⟨contents⟩⟩
        rcases contents with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, _ | ⟨e, _ | ⟨f, _ | ⟨g, _ | ⟨h, rest⟩⟩⟩⟩⟩⟩⟩⟩
        all_goals try simp [ByteArray.size] at enough
        change «decodes_every_header_and_leaves_the_exact_suffix:ensures/1»
          (GridCodecProofs.wireBytes (a :: b :: c :: d :: e :: f :: g :: h :: rest)) = _
        have readByte (byte : UInt8) (tail : List UInt8) :
            Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
                (.integer 8) 1 false false =
              some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
          Lynx.Term.Bitstring.matchInteger_byte byte tail _
        have readWord := GridCodecProofs.matchInteger_wireLE16
        have readTail := GridCodecProofs.matchTail_wireBytes
        dsimp only [GridCodecProofs.wireBytes] at readByte readWord readTail
        simp only [«decodes_every_header_and_leaves_the_exact_suffix:ensures/1», «observed_header/1», «describe_header/1»,
          «reference_header/1», Elixir.GridCodec.Header.«decode/1», GridCodecProofs.wireBytes, readByte,
          readWord, readTail, Lynx.Term.Bitstring.extract_some]
        simp [Bind.bind, Pure.pure, Except.pure, Erlang.erlang.«=:=/2»,
          Lynx.Term.getMapKeys] <;> rfl
      · simp [aligned] at requires
      """

    law decoder_gate_agrees_with_wire_identity_and_version(input, template, schema, version),
      requires:
        is_binary(input) and is_integer(template) and is_integer(schema) and is_integer(version),
      expects:
        describe_header(Header.decode_for(input, template, schema, version)) ===
          expected_gate(input, template, schema, version),
      proof:
        ~LEAN"exact GridCodecProofs.HeaderGate.checkAll input template schema version requires"

    law forward_decoder_gate_admits_newer_versions_only_with_a_larger_fixed_block(
          input,
          template,
          schema,
          version,
          reader_block
        ),
        requires:
          is_binary(input) and is_integer(template) and is_integer(schema) and
            is_integer(version) and is_integer(reader_block),
        expects:
          describe_header(
            Header.decode_for_forward(input, template, schema, version, reader_block)
          ) === expected_forward_gate(input, template, schema, version, reader_block),
        proof: ~LEAN"""
        exact GridCodecProofs.HeaderGate.checkForward input template schema version reader_block requires
        """

    law template_id_agrees_with_octets_two_and_three(input),
      requires: is_binary(input) and byte_size(input) >= 4,
      expects: Header.template_id(input) === reference_template(input),
      proof: ~LEAN"""
      cases input <;>
        simp [«template_id_agrees_with_octets_two_and_three:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i bytes last valid
      by_cases aligned : last = 0
      · subst last
        have enough : (4 : Int) ≤ bytes.size := by
          simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
        rcases bytes with ⟨⟨contents⟩⟩
        rcases contents with _ | ⟨a, _ | ⟨b, _ | ⟨low, _ | ⟨high, rest⟩⟩⟩⟩
        all_goals try simp [ByteArray.size] at enough
        change «template_id_agrees_with_octets_two_and_three:ensures/1»
          (GridCodecProofs.wireBytes (a :: b :: low :: high :: rest)) = _
        have skipBlock : Lynx.Term.Bitstring.matchBinary
              (GridCodecProofs.wireBytes (a :: b :: low :: high :: rest)) (.integer 2) 8 =
            some (GridCodecProofs.wireBytes [a, b], GridCodecProofs.wireBytes (low :: high :: rest)) :=
          GridCodecProofs.matchBinary_byte_prefix [a, b] (low :: high :: rest)
        have readBlock : Lynx.Term.Bitstring.matchInteger
              (GridCodecProofs.wireBytes (a :: b :: low :: high :: rest)) (.integer 16) 1 false false =
            some (.integer ((a.toNat * 256 + b.toNat : Nat) : Int), GridCodecProofs.wireBytes (low :: high :: rest)) := by
          simpa only [GridCodecProofs.wireBytes, List.cons_append, List.nil_append,
            List.foldl_cons, List.foldl_nil, Nat.zero_mul, Nat.zero_add] using
            Lynx.Term.Bitstring.matchInteger_bytes [a, b] (low :: high :: rest)
              (Lynx.Term.Bitstring.valid_aligned _) 16 rfl
        have readByte (byte : UInt8) (tail : List UInt8) :
            Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
                (.integer 8) 1 false false =
              some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
          Lynx.Term.Bitstring.matchInteger_byte byte tail _
        simp only [«template_id_agrees_with_octets_two_and_three:ensures/1»,
          Elixir.GridCodec.Header.«template_id/1», «reference_template/1», skipBlock, readBlock,
          GridCodecProofs.matchInteger_wireLE16, readByte, GridCodecProofs.matchTail_wireBytes,
          Lynx.Term.Bitstring.extract_some]
        simp [Pure.pure, Except.pure, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """

    law rejects_every_short_template_prefix(input),
      requires: is_binary(input) and byte_size(input) < 4,
      expects: Header.template_id(input) === {:error, :insufficient_data},
      proof: ~LEAN"""
      have readField (bits : List Bool) (little : Bool) :
          Lynx.Term.Bitstring.matchInteger (Lynx.Term.Bitstring.ofBits bits) (.integer 16) 1 false little =
            if 16 ≤ bits.length then
              some (.integer (Lynx.Term.Bitstring.decodeInteger (bits.take 16) little),
                Lynx.Term.Bitstring.ofBits (bits.drop 16))
            else none := by
        simp [Lynx.Term.Bitstring.matchInteger, Lynx.Term.Bitstring.ofBits]
      cases input <;>
        simp [«rejects_every_short_template_prefix:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i bytes last valid
      by_cases aligned : last = 0
      · subst last
        have short : (bytes.size : Int) < 4 := by
          simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
        let bits := Lynx.Term.Bitstring.toBits bytes 0
        have length : bits.length < 32 := by
          have eq : bits.length = bytes.size * 8 := GridCodecProofs.aligned_bit_length bytes
          omega
        have guardPassed : Erlang.erlang.«</2» (.integer bytes.size) (.integer 4) =
            .ok Lynx.Term.true := by simp [short]
        have decoded : Elixir.GridCodec.Header.«template_id/1» (.bitstring bytes 0 valid) =
            .ok (.tuple #[.atom "error", .atom "insufficient_data"]) := by
          unfold Elixir.GridCodec.Header.«template_id/1»
          have first := readField bits false
          rw [Lynx.Term.Bitstring.ofBits_toBits_aligned] at first
          have second : ¬ 16 ≤ (bits.drop 16).length := by simp only [List.length_drop]; omega
          by_cases enough : 16 ≤ bits.length <;>
            simp only [first, readField, enough, second, ite_true, ite_false,
              Lynx.Term.Bitstring.extract_some, Lynx.Term.Bitstring.extract_none] <;>
            simp [Erlang.erlang.«byte_size/1», guardPassed]
        simp [«rejects_every_short_template_prefix:ensures/1», decoded]
      · simp [aligned] at requires
      """

    law rejects_short_header(input),
      requires: is_binary(input) and byte_size(input) < 8,
      expects: Header.decode(input) === {:error, {:insufficient_data, byte_size(input), 8}},
      proof: ~LEAN"exact GridCodecProofs.HeaderGate.rejectsShort input requires"
  end

  laws "header wire format" do
    # Valid headers always provide both required keys.
    cutoff &KeyError.exception/1

    law encodes_little_endian,
      expects:
        Header.encode(
          block_length: 0x1234,
          template_id: 0x5678,
          schema_id: 0x9ABC,
          version: 0xDEF0
        ) ===
          @header

    law encodes_default_schema_and_version,
      expects:
        Header.encode(block_length: 0, template_id: 65_535) === <<0, 0, 255, 255, 0, 0, 1, 0>>

    law reads_template_id_from_prefix,
      expects: Header.template_id(<<0x34, 0x12, 0x78, 0x56>>) === {:ok, 0x5678}
  end
end
