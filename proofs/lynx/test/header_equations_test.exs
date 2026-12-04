defmodule GridCodec.Lynx.HeaderEquationsTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Header

  @suffix :binary.copy(<<0, 253, 1, 129>>, 6)
  @wire <<0x1234::little-16, 0x5678::little-16, 0x9ABC::little-16, 0xDEF0::little-16,
          @suffix::binary>>
  @expected {:ok,
             %{block_length: 0x1234, template_id: 0x5678, schema_id: 0x9ABC, version: 0xDEF0},
             @suffix}

  defp expected_from_octets(<<a, b, c, d, e, f, g, h, suffix::binary>>) do
    {:ok,
     %{
       block_length: a + 256 * b,
       template_id: c + 256 * d,
       schema_id: e + 256 * f,
       version: g + 256 * h
     }, suffix}
  end

  # Lean maps list their bindings in an unspecified order, so the equations
  # state what the decoded map binds, never the order of its entries.
  @decoder_equations ~LEAN"""
  open _root_.Lynx _root_.Lynx.Term.Bitstring GridCodecProofs in
  exact (by
    let word (low high : UInt8) : Int := (low.toNat : Int) + 256 * (high.toNat : Int)
    let fields (a b c d e f g h : UInt8) : List (Term × Term) :=
      [(.atom "block_length", .integer (word a b)), (.atom "template_id", .integer (word c d)),
        (.atom "schema_id", .integer (word e f)), (.atom "version", .integer (word g h))]
    have readWord (low high : UInt8) (tail : List UInt8) :
        matchInteger (wireBytes (low :: high :: tail)) (.integer 16) 1 Bool.false Bool.true =
          some (.integer (word low high), wireBytes tail) := by
      first
      | simpa only [wireBytes, word, List.cons_append, List.nil_append, List.foldr_cons,
          List.foldr_nil, Nat.mul_zero, Nat.add_zero, Int.natCast_add, Int.natCast_mul,
          show ((256 : Nat) : Int) = 256 from rfl] using
          matchInteger_little_bytes [low, high] tail (valid_aligned _) 16 rfl
      | exact matchInteger_wireLE16 low high tail
    have decoder (a b c d e f g h : UInt8) (tail : List UInt8) :
        ∃ entries, Elixir.GridCodec.Header.«decode/1»
            (wireBytes (a :: b :: c :: d :: e :: f :: g :: h :: tail)) =
          .ok (.tuple #[.atom "ok", .map entries, wireBytes tail]) ∧
          ∀ q, Term.mapLookup entries q = Term.mapLookup (fields a b c d e f g h) q :=
      ⟨_, by
        rw [Elixir.GridCodec.Header.«decode/1»]
        simp only [readWord, matchTail_wireBytes, extract_some] <;> rfl,
        by simp only [fields]; map_lookups⟩
  """

  @symbolic_equations ~LEAN"""
    have readByte (byte : UInt8) (tail : List UInt8) :
        matchInteger (wireBytes (byte :: tail)) (.integer 8) 1 Bool.false Bool.false =
          some (.integer byte.toNat, wireBytes tail) := matchInteger_byte byte tail _
    have reference (a b c d e f g h : UInt8) (tail : List UInt8) :
        ∃ entries, «expected_from_octets/1»
            (wireBytes (a :: b :: c :: d :: e :: f :: g :: h :: tail)) =
          .ok (.tuple #[.atom "ok", .map entries, wireBytes tail]) ∧
          ∀ q, Term.mapLookup entries q = Term.mapLookup (fields a b c d e f g h) q :=
      ⟨_, by
        rw [«expected_from_octets/1»]
        simp only [readByte, matchTail_wireBytes, extract_some, Lynx.Except.ok_bind,
          Erlang.erlang.«+/2_integers», Erlang.erlang.«*/2_integers»] <;> rfl,
        by simp only [fields]; map_lookups⟩
    cases input <;>
      simp [«every_header_preserves_fields_and_suffix:requires/1», Erlang.erlang.«is_binary/1»] at requires
    rename_i bytes last valid
    by_cases aligned : last = 0
    · subst last
      have enough : (8 : Int) ≤ bytes.size := by
        simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
      rcases bytes with ⟨⟨contents⟩⟩
      rcases contents with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, _ | ⟨e, _ | ⟨f, _ | ⟨g, _ | ⟨h, tail⟩⟩⟩⟩⟩⟩⟩⟩
      all_goals try simp [ByteArray.size] at enough
      change «every_header_preserves_fields_and_suffix:ensures/1»
        (wireBytes (a :: b :: c :: d :: e :: f :: g :: h :: tail)) = _
      unfold «every_header_preserves_fields_and_suffix:ensures/1»
      obtain ⟨decoded, decodes, decodedFields⟩ := decoder a b c d e f g h tail
      obtain ⟨referenced, references, referencedFields⟩ := reference a b c d e f g h tail
      rw [decodes, Lynx.Except.ok_bind, references, Lynx.Except.ok_bind]
      exact exactOk _ _ _ fun q => (decodedFields q).trans (referencedFields q).symm
    · simp [aligned] at requires)
  """

  test "the real decoder returns the four values and arbitrary suffix bytes" do
    assert Header.decode(@wire) === @expected

    suffix = <<0, 255, 128>>
    packet = <<0::little-16, 65_535::little-16, 256::little-16, 512::little-16, suffix::binary>>
    assert Header.decode(packet) === expected_from_octets(packet)
  end

  if System.get_env("LYNX_HEADER_BENCHMARK") == "1" do
    @concrete_equations ~LEAN"""
      let tail : List UInt8 := (List.replicate 6 [0, 253, 1, 129]).flatten
      unfold «header_by_equations:ensures/0»
      change (do
        let decoded ← Elixir.GridCodec.Header.«decode/1»
          (wireBytes (52 :: 18 :: 120 :: 86 :: 188 :: 154 :: 240 :: 222 :: tail))
        Erlang.erlang.«=:=/2» decoded _) = .ok Term.true
      obtain ⟨decoded, decodes, decodedFields⟩ := decoder 52 18 120 86 188 154 240 222 tail
      rw [decodes, Lynx.Except.ok_bind]
      exact exactOk _ _ _ fun q => (decodedFields q).trans (by map_lookups))
    """

    laws "header proof by reduction", options: [maxRecDepth: 8192, maxHeartbeats: 2_000_000] do
      law header_by_reduction,
        expects: Header.decode(@wire) === @expected,
        proof: ~LEAN"rfl"
    end

    laws "header proof by field equations",
      options: [maxRecDepth: 8192, maxHeartbeats: 2_000_000] do
      prelude "lean"

      law header_by_equations,
        expects: Header.decode(@wire) === @expected,
        proof: %{
          @decoder_equations
          | source: @decoder_equations.source <> @concrete_equations.source
        }
    end
  end

  laws "exact little-endian header and suffix", options: [maxRecDepth: 8192] do
    prelude "lean"

    law every_header_preserves_fields_and_suffix(input),
      requires: is_binary(input) and byte_size(input) >= 8,
      expects: Header.decode(input) === expected_from_octets(input),
      proof: %{
        @decoder_equations
        | source: @decoder_equations.source <> @symbolic_equations.source
      }
  end
end
