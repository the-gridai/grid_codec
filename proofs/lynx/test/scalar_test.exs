defmodule GridCodec.Lynx.ScalarTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.{Bool, F32, F64, I8, I16, I32, I64, U8, U16, U32, U64}

  laws "fixed-width integer wire values", options: [maxRecDepth: 8192] do
    law unsigned_little_endian,
      expects:
        U8.get_value(<<9, 254, 7>>, 1, :little) === 254 and
          U16.get_value(<<9, 0x34, 0x12, 7>>, 1, :little) === 0x1234 and
          U32.get_value(<<9, 0x78, 0x56, 0x34, 0x12, 7>>, 1, :little) === 0x12345678 and
          U64.get_value(<<9, 0xEF, 0xCD, 0xAB, 0x89, 0x67, 0x45, 0x23, 0x01, 7>>, 1, :little) ===
            0x0123456789ABCDEF

    law signed_big_endian,
      expects:
        I8.get_value(<<9, 0x81, 7>>, 1, :big) === -127 and
          I16.get_value(<<9, 0xFF, 0x00, 7>>, 1, :big) === -256 and
          I32.get_value(<<9, 0xFF, 0xFE, 0xFD, 0xFC, 7>>, 1, :big) === -66052 and
          I64.get_value(<<9, 0xFF, 0xFE, 0xFD, 0xFC, 0xFB, 0xFA, 0xF9, 0xF8, 7>>, 1, :big) ===
            -0x01020304050608

    law integer_null_sentinels,
      expects:
        U8.get_value(<<0xFF>>, 0, :little) === nil and
          U16.get_value(<<0xFF, 0xFF>>, 0, :little) === nil and
          U32.get_value(<<0xFFFFFFFF::32>>, 0, :big) === nil and
          U64.get_value(<<0xFFFFFFFFFFFFFFFF::64>>, 0, :big) === nil and
          I8.get_value(<<0x80>>, 0, :little) === nil and
          I16.get_value(<<0, 0x80>>, 0, :little) === nil and
          I32.get_value(<<0x80000000::32>>, 0, :big) === nil and
          I64.get_value(<<0x8000000000000000::64>>, 0, :big) === nil
  end

  laws "boolean and byte wire values" do
    law canonical_boolean_bytes,
      expects:
        Bool.get_value(<<0>>, 0, :little) === false and
          Bool.get_value(<<1>>, 0, :little) === true and
          Bool.get_value(<<255>>, 0, :little) === nil

    law noncanonical_boolean_bytes,
      expects:
        Bool.get_value(<<9, 2, 0>>, 1, :little) === true and
          Bool.get_value(<<9, 254, 0>>, 1, :big) === true

    law byte_decoders(byte),
      requires: is_integer(byte) and byte >= 0 and byte <= 255,
      expects:
        U8.get_value(<<byte>>, 0, :little) === if(byte == 255, do: nil, else: byte) and
          Bool.get_value(<<byte>>, 0, :little) ===
            (cond do
               byte == 0 -> false
               byte == 255 -> nil
               true -> true
             end),
      proof: ~LEAN"""
      cases byte <;>
        simp [«byte_decoders:requires/1», Erlang.erlang.«is_integer/1»] at requires
      rename_i value
      have bounds : 0 ≤ value ∧ value ≤ 255 := by
        simpa [Lynx.Term.true, Lynx.Term.false] using requires
      obtain ⟨n, rfl⟩ : ∃ n : Nat, (n : Int) = value :=
        ⟨value.toNat, Int.toNat_of_nonneg bounds.1⟩
      let bits := Lynx.Term.Bitstring.integerBits n 8 false
      have width : bits.length = 8 := Lynx.Term.Bitstring.integerBits_length _ _ _
      have aligned : Lynx.Term.Bitstring.ofBits bits =
          .bitstring (Lynx.Term.Bitstring.pack bits) 0 (Lynx.Term.Bitstring.valid_aligned _) := by
        simp [Lynx.Term.Bitstring.ofBits, width]
      have skipZero :
          Lynx.Term.Bitstring.matchBinary (Lynx.Term.Bitstring.ofBits bits) (.integer 0) 8 =
            some (Lynx.Term.Bitstring.ofBits [], Lynx.Term.Bitstring.ofBits bits) := by
        simp [Lynx.Term.Bitstring.matchBinary_eq_bitwise, Lynx.Term.Bitstring.ofBits]
      have readByte :
          Lynx.Term.Bitstring.matchInteger (Lynx.Term.Bitstring.ofBits bits) (.integer 8) 1 false false =
            some (.integer n, Lynx.Term.Bitstring.ofBits []) := by
        have matchedPrefix := Lynx.Term.Bitstring.matchInteger_prefix bits []
        have decoded : Lynx.Term.Bitstring.decodeInteger bits false = n := by
          apply (Lynx.Term.Bitstring.decodeInteger_integerBits n 8).trans
          exact Nat.mod_eq_of_lt (by omega)
        rw [List.append_nil, width, decoded] at matchedPrefix
        exact matchedPrefix
      rw [aligned] at skipZero readByte
      have build : Lynx.Term.Bitstring.integerSegment (.integer (n : Int)) (.integer 8) 1 false =
          .ok (.bitstring (Lynx.Term.Bitstring.pack bits) 0 (Lynx.Term.Bitstring.valid_aligned _)) := by
        exact (Lynx.Term.Bitstring.integerSegment_bits n 8).trans (congrArg Except.ok aligned)
      have emptyTail : Lynx.Term.Bitstring.matchTail (Lynx.Term.Bitstring.ofBits []) (.atom "all") 8 = true := rfl
      by_cases nullByte : n = 255
      · subst n
        rfl
      by_cases zeroByte : n = 0
      · subst n
        rfl
      have nullInt : (n : Int) ≠ 255 := by omega
      simp [«byte_decoders:ensures/1», build, Elixir.GridCodec.Types.U8.«get_value/3»,
        Elixir.GridCodec.Types.Bool.«get_value/3», skipZero, readByte, emptyTail,
        nullInt, zeroByte, Lynx.Term.true, Lynx.Term.false]
      """
  end

  laws "IEEE floating-point wire values", options: [maxRecDepth: 8192] do
    law finite_values,
      expects:
        F32.get_value(<<9, 0, 0, 0xC0, 0x3F, 7>>, 1, :little) === 1.5 and
          F64.get_value(<<9, 0xC0, 0x02, 0, 0, 0, 0, 0, 0, 7>>, 1, :big) === -2.25
  end
end
