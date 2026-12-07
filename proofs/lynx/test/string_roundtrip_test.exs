defmodule GridCodec.Lynx.StringRoundtripTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.String, as: WireString

  laws "string8 roundtrip" do
    prelude "lean"
    # The precondition keeps the length prefix nonzero and within its byte.
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1

    law nonempty_string8_preserves_remainder(input, remainder),
      requires:
        is_binary(input) and byte_size(input) > 0 and byte_size(input) <= 255 and
          is_binary(remainder),
      ensures: WireString.decode8(WireString.encode8(input) <> remainder) === {input, remainder},
      proof: ~LEAN"""
      cases input <;>
        simp [«nonempty_string8_preserves_remainder:requires/2», Erlang.erlang.«is_binary/1»] at requires
      rename_i bytes last valid
      by_cases aligned : last = 0
      · subst last
        have assumptions : (bytes ≠ ByteArray.empty ∧ (bytes.size : Int) ≤ 255) ∧
            Erlang.erlang.«is_binary/1» remainder = .ok Lynx.Term.true := by
          simpa [Erlang.erlang.«is_binary/1», Erlang.erlang.«byte_size/1»,
            Lynx.Term.true, Lynx.Term.false] using requires
        have domain := assumptions.1
        have remainderBinary := assumptions.2
        cases remainder <;> simp [Erlang.erlang.«is_binary/1»] at remainderBinary
        rename_i tail tailLast tailValid
        have tailAligned : tailLast = 0 := by
          by_cases h : tailLast = 0
          · exact h
          · simp [h] at remainderBinary
        subst tailLast
        have positive : 0 < bytes.size := Nat.pos_of_ne_zero (mt ByteArray.size_eq_zero_iff.mp domain.1)
        let payload := Lynx.Term.Bitstring.toBits bytes 0
        let size := bytes.size
        let prefixBits := Lynx.Term.Bitstring.integerBits size 8 false
        have payloadSize : payload.length = size * 8 := GridCodecProofs.aligned_bit_length bytes
        have original : Lynx.Term.Bitstring.ofBits payload = .bitstring bytes 0 valid :=
          Lynx.Term.Bitstring.ofBits_toBits_aligned bytes
        have copied :
            Lynx.Term.Bitstring.binarySegment (.bitstring bytes 0 valid) (.atom "all") 8 =
              .ok (.bitstring bytes 0 valid) := by
          have len : Lynx.Term.Bitstring.bitSize bytes 0 = size * 8 := by
            simpa only [payload, Lynx.Term.Bitstring.toBits, List.length_map, List.length_range] using payloadSize
          simp [Lynx.Term.Bitstring.binarySegment, len]
        have built : Lynx.Term.Bitstring.integerSegment (.integer (size : Int)) (.integer 8) 1 false =
            .ok (Lynx.Term.Bitstring.ofBits prefixBits) :=
          Lynx.Term.Bitstring.integerSegment_bits size 8
        have appended := Lynx.Term.Bitstring.append_bits prefixBits payload
        rw [original] at appended
        have encoded :
            Elixir.GridCodec.Types.String.«encode8/1» (.bitstring bytes 0 valid) =
              .ok (Lynx.Term.Bitstring.ofBits (prefixBits ++ payload)) := by
          rcases bytes with ⟨⟨contents⟩⟩
          cases contents with
          | nil => simp [ByteArray.size] at positive
          | cons head tail =>
            simp [Elixir.GridCodec.Types.String.«encode8/1», Erlang.erlang.«is_binary/1»,
              Erlang.erlang.«byte_size/1», domain.2, Lynx.Term.true]
            simp only [copied, Except.bind]
            rw [built]
            exact appended
        let tailBits := Lynx.Term.Bitstring.toBits tail 0
        have tailOriginal : Lynx.Term.Bitstring.ofBits tailBits = .bitstring tail 0 tailValid :=
          Lynx.Term.Bitstring.ofBits_toBits_aligned tail
        have copyTail :
            Lynx.Term.Bitstring.binarySegment (.bitstring tail 0 tailValid) (.atom "all") 8 =
              .ok (.bitstring tail 0 tailValid) :=
          Lynx.Term.Bitstring.binarySegment_aligned tail
        have copyEncoded :
            Lynx.Term.Bitstring.binarySegment (Lynx.Term.Bitstring.ofBits (prefixBits ++ payload))
                (.atom "all") 8 = .ok (Lynx.Term.Bitstring.ofBits (prefixBits ++ payload)) := by
          have prefixSize : prefixBits.length = 8 := Lynx.Term.Bitstring.integerBits_length ..
          simp only [Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.ofBits,
            Lynx.Term.Bitstring.pack_bitSize]
          simp [prefixSize, payloadSize]
        have joined := Lynx.Term.Bitstring.append_bits (prefixBits ++ payload) tailBits
        rw [tailOriginal, List.append_assoc] at joined
        have readLength :
            Lynx.Term.Bitstring.matchInteger (Lynx.Term.Bitstring.ofBits (prefixBits ++ (payload ++ tailBits)))
                (.integer 8) 1 false false =
              some (.integer size, Lynx.Term.Bitstring.ofBits (payload ++ tailBits)) := by
          have decodedLength : Lynx.Term.Bitstring.decodeInteger prefixBits false = size :=
            (Lynx.Term.Bitstring.decodeInteger_integerBits size 8).trans (Nat.mod_eq_of_lt (by dsimp [size]; omega))
          have field := Lynx.Term.Bitstring.matchInteger_prefix prefixBits (payload ++ tailBits)
          rw [Lynx.Term.Bitstring.integerBits_length, decodedLength] at field
          exact field
        have readPayload :
            Lynx.Term.Bitstring.matchBinary (Lynx.Term.Bitstring.ofBits (payload ++ tailBits))
                (.integer size) 8 =
              some (Lynx.Term.Bitstring.ofBits payload, Lynx.Term.Bitstring.ofBits tailBits) := by
          simp only [Lynx.Term.Bitstring.matchBinary_eq_bitwise, Lynx.Term.Bitstring.ofBits,
            Lynx.Term.Bitstring.pack_toBits]
          simp [← payloadSize]
        rw [original, tailOriginal] at readPayload
        have payloadTail :
            Lynx.Term.Bitstring.matchTail (Lynx.Term.Bitstring.ofBits (payload ++ tailBits))
                (.atom "all") 1 = true := by
          simp [Lynx.Term.Bitstring.matchTail, Lynx.Term.Bitstring.ofBits, Nat.mod_one]
        have remainderTail :
            Lynx.Term.Bitstring.matchTail (.bitstring tail 0 tailValid) (.atom "all") 8 = true := by
          simp [Lynx.Term.Bitstring.matchTail, Lynx.Term.Bitstring.bitSize]
          split <;> omega
        have nonzero : size ≠ 0 := by dsimp [size]; omega
        have decoded :
            Elixir.GridCodec.Types.String.«decode8/1»
                (Lynx.Term.Bitstring.ofBits (prefixBits ++ (payload ++ tailBits))) =
              .ok (.tuple #[.bitstring bytes 0 valid, .bitstring tail 0 tailValid]) := by
          unfold Elixir.GridCodec.Types.String.«decode8/1»
          simp only [readLength, Lynx.Term.Bitstring.extract_some]
          simp [nonzero, payloadTail, readPayload, remainderTail]
        simp [«nonempty_string8_preserves_remainder:ensures/2», encoded, copyEncoded, copyTail,
          joined, decoded, Except.bind, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """

    law null_string8_preserves_remainder(remainder),
      requires: is_binary(remainder),
      ensures: WireString.decode8(<<0, remainder::binary>>) === {nil, remainder},
      proof: ~LEAN"""
      cases remainder <;>
        simp [«null_string8_preserves_remainder:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i tail last valid
      by_cases aligned : last = 0
      · subst last
        let bits := Lynx.Term.Bitstring.toBits tail 0
        let zeroBits := Lynx.Term.Bitstring.integerBits 0 8 false
        have tailOriginal : Lynx.Term.Bitstring.ofBits bits = .bitstring tail 0 valid :=
          Lynx.Term.Bitstring.ofBits_toBits_aligned tail
        have built : Lynx.Term.Bitstring.integerSegment (.integer 0) (.integer 8) 1 false =
            .ok (Lynx.Term.Bitstring.ofBits zeroBits) :=
          Lynx.Term.Bitstring.integerSegment_bits 0 8
        have joined := Lynx.Term.Bitstring.append_bits zeroBits bits
        rw [tailOriginal] at joined
        have copied : Lynx.Term.Bitstring.binarySegment (.bitstring tail 0 valid) (.atom "all") 8 =
            .ok (.bitstring tail 0 valid) :=
          Lynx.Term.Bitstring.binarySegment_aligned tail
        have readLength :
            Lynx.Term.Bitstring.matchInteger (Lynx.Term.Bitstring.ofBits (zeroBits ++ bits))
                (.integer 8) 1 false false =
              some (.integer 0, .bitstring tail 0 valid) := by
          have matched := Lynx.Term.Bitstring.matchInteger_prefix zeroBits bits
          rw [Lynx.Term.Bitstring.integerBits_length, tailOriginal] at matched
          exact matched
        have matchesTail : Lynx.Term.Bitstring.matchTail (.bitstring tail 0 valid) (.atom "all") 8 = true := by
          simp [Lynx.Term.Bitstring.matchTail, Lynx.Term.Bitstring.bitSize]
          split <;> omega
        have decoded : Elixir.GridCodec.Types.String.«decode8/1» (Lynx.Term.Bitstring.ofBits (zeroBits ++ bits)) =
            .ok (.tuple #[.atom "nil", .bitstring tail 0 valid]) := by
          unfold Elixir.GridCodec.Types.String.«decode8/1»
          simp [readLength, Lynx.Term.Bitstring.extract_some, matchesTail]
        simp [«null_string8_preserves_remainder:ensures/1», built, copied, joined, decoded,
          Except.bind, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """
  end
end
