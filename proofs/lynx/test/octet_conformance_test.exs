defmodule GridCodec.Lynx.OctetConformanceTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.{OctetRecord, SchemaWireProof}
  require OctetRecord

  @schema_wire SchemaWireProof.prepare(OctetRecord)

  # The reference layout has two octets in order, with 0xFF reserved per field.
  # The boolean writer uses 0 and 1; the reader accepts noncanonical true bytes.
  defp count_value(255), do: nil
  defp count_value(byte), do: byte
  defp flag_value(255), do: nil
  defp flag_value(byte), do: byte != 0

  laws "generated octet writer", options: [maxRecDepth: 8192] do
    prelude "lean"
    cutoff &String.Chars.to_string/1
    cutoff &Kernel.inspect/1
    cutoff &ArgumentError.exception/1
    cutoff &Exception.message/1
    cutoff &Exception.normalize/3
    cutoff &GridCodec.ValidationError.field_from_argument_error/1

    law payload_has_canonical_octets(count),
      requires: is_integer(count) and count >= 0 and count <= 255,
      ensures:
        OctetRecord.encode(%OctetRecord{count: count_value(count), enabled: false}, header: false) ===
          {:ok, <<count, 0>>} and
          OctetRecord.encode(%OctetRecord{count: count_value(count), enabled: true},
            header: false
          ) ===
            {:ok, <<count, 1>>} and
          OctetRecord.encode(%OctetRecord{count: count_value(count), enabled: nil}, header: false) ===
            {:ok, <<count, 255>>},
      proof: ~LEAN"""
      cases count <;>
        simp [«payload_has_canonical_octets:requires/1», Erlang.erlang.«is_integer/1»] at requires
      rename_i value
      have bounds : 0 ≤ value ∧ value ≤ 255 := by
        simpa [Lynx.Term.true, Lynx.Term.false] using requires
      have allowed :
          Lynx.Except.andAlso (Erlang.erlang.«is_integer/1» (.integer value))
            (Lynx.Except.andAlso (Erlang.erlang.«>=/2» (.integer value) (.integer 0))
              (Erlang.erlang.«=</2» (.integer value) (.integer 255))) = .ok Lynx.Term.true := by
        simp [Erlang.erlang.«is_integer/1», bounds.1, bounds.2, Lynx.Term.true]
      by_cases sentinel : value = 255
      · subst value
        rfl
      -- What the record binds; the proofs never restate the order of its entries.
      let bindings (flag count : Lynx.Term) : List (Lynx.Term × Lynx.Term) :=
        [(.atom "__struct__", .atom "Elixir.GridCodec.Lynx.OctetRecord"),
          (.atom "count", count), (.atom "enabled", flag)]
      have structKey (flag count : Lynx.Term) :
          Lynx.Term.getMapKeys [.atom "__struct__"] (.map (bindings flag count)) =
            [.atom "Elixir.GridCodec.Lynx.OctetRecord"] := rfl
      have countKey (flag count : Lynx.Term) :
          Lynx.Term.getMapKeys [.atom "count"] (.map (bindings flag count)) = [count] := rfl
      have flagKey (flag count : Lynx.Term) :
          Lynx.Term.getMapKeys [.atom "enabled"] (.map (bindings flag count)) = [flag] := rfl
      let opts : Lynx.Term := .cons (.tuple #[.atom "header", .atom "false"]) .nil
      have headerOption : Elixir.Keyword.«get/3» opts (.atom "header") (.atom "true") =
          .ok (.atom "false") := rfl
      have payload (flag : String) (byte : Int)
          (code : (if flag = "true" then 1 else if flag = "false" then 0 else 255) = byte)
          (entries : List (Lynx.Term × Lynx.Term))
          (same : ∀ q, Lynx.Term.mapLookup entries q =
            Lynx.Term.mapLookup (bindings (.atom flag) (.integer value)) q) :
          Elixir.GridCodec.Lynx.OctetRecord.«encode_payload/1» (.map entries) =
            Except.bind (Lynx.Term.Bitstring.integerSegment (.integer value) (.integer 8) 1 false)
              (fun left => Except.bind
                (Lynx.Term.Bitstring.integerSegment (.integer byte) (.integer 8) 1 false)
                (Lynx.Term.Bitstring.append left)) := by
        have keys := GridCodecProofs.keysOf _ _ same
        unfold Elixir.GridCodec.Lynx.OctetRecord.«encode_payload/1»
        simp only [↓keys, structKey, countKey, flagKey, Bind.bind, Except.bind, Pure.pure, Except.pure,
          allowed, Lynx.Except.guard, Lynx.Except.tryWith_ok, Lynx.Term.true]
        subst byte
        by_cases isTrue : flag = "true"
        · subst flag
          rfl
        by_cases isFalse : flag = "false"
        · subst flag
          rfl
        simp [isTrue, isFalse]
      let first := UInt8.ofNat value.toNat
      have firstValue : (first.toNat : Int) = value := by
        have small : value.toNat < 256 := by omega
        simpa [first, UInt8.toNat_ofNat, Nat.mod_eq_of_lt small] using Int.toNat_of_nonneg bounds.1
      have firstSegment :
          Lynx.Term.Bitstring.integerSegment (.integer value) (.integer 8) 1 false =
            .ok (GridCodecProofs.wireBytes [first]) := by
        rw [← firstValue]
        exact Lynx.Term.Bitstring.integerSegment_byte first
      have encoded (flag : String) (byte : UInt8)
          (code : (if flag = "true" then 1 else if flag = "false" then 0 else 255) = (byte.toNat : Int))
          (entries : List (Lynx.Term × Lynx.Term))
          (same : ∀ q, Lynx.Term.mapLookup entries q =
            Lynx.Term.mapLookup (bindings (.atom flag) (.integer value)) q) :
          Elixir.GridCodec.Lynx.OctetRecord.«encode/2» (.map entries) opts =
            .ok (.tuple #[.atom "ok", GridCodecProofs.wireBytes [first, byte]]) := by
        have secondSegment :
            Lynx.Term.Bitstring.integerSegment (.integer byte.toNat) (.integer 8) 1 false =
              .ok (GridCodecProofs.wireBytes [byte]) := Lynx.Term.Bitstring.integerSegment_byte byte
        have joined :
            Lynx.Term.Bitstring.append (GridCodecProofs.wireBytes [first]) (GridCodecProofs.wireBytes [byte]) =
              .ok (GridCodecProofs.wireBytes [first, byte]) :=
          Lynx.Term.Bitstring.append_bytes [first] [byte]
        have bytes := payload flag (byte.toNat : Int) code entries same
        have keys := GridCodecProofs.keysOf _ _ same
        simp only [firstSegment, secondSegment, Except.bind, joined] at bytes
        dsimp only [opts] at headerOption ⊢
        unfold Elixir.GridCodec.Lynx.OctetRecord.«encode/2»
        simp only [↓keys, structKey, headerOption, Bind.bind, Except.bind, Pure.pure, Except.pure,
          Lynx.Except.guard, Lynx.Except.tryWith_ok,
          show Lynx.Term.isMember (.atom "false") [.atom "false", .atom "nil"] = .atom "true" from rfl, bytes]
      have zero := encoded "false" 0 rfl
      have one := encoded "true" 1 rfl
      have null := encoded "nil" 255 rfl
      have appendByte (byte : UInt8) :
          Lynx.Term.Bitstring.append (GridCodecProofs.wireBytes [first]) (GridCodecProofs.wireBytes [byte]) =
            .ok (GridCodecProofs.wireBytes [first, byte]) :=
        Lynx.Term.Bitstring.append_bytes [first] [byte]
      have byte0 : Lynx.Term.Bitstring.integerSegment (.integer 0) (.integer 8) 1 false =
          .ok (GridCodecProofs.wireBytes [0]) := Lynx.Term.Bitstring.integerSegment_byte 0
      have byte1 : Lynx.Term.Bitstring.integerSegment (.integer 1) (.integer 8) 1 false =
          .ok (GridCodecProofs.wireBytes [1]) := Lynx.Term.Bitstring.integerSegment_byte 1
      have byte255 : Lynx.Term.Bitstring.integerSegment (.integer 255) (.integer 8) 1 false =
          .ok (GridCodecProofs.wireBytes [255]) := Lynx.Term.Bitstring.integerSegment_byte 255
      dsimp only [opts] at zero one null
      have counted : «count_value/1» (.integer value) = .ok (.integer value) := by
        simp [«count_value/1», sentinel]
      simp only [«payload_has_canonical_octets:ensures/1», counted, Lynx.Term.list,
        Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
      rw [zero, one, null]
      · simp [firstSegment, byte0, byte1, byte255, appendByte, Except.bind, Pure.pure, Except.pure]
      all_goals simp only [bindings]; map_lookups
      """
  end

  laws "generated octet reader", options: [maxRecDepth: 8192] do
    prelude SchemaWireProof.directory(@schema_wire, "lean")
    cutoff &Kernel.inspect/1
    cutoff &Kernel.inspect/2
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1
    cutoff &Exception.normalize/3

    law payload_decode_and_get_agree_with_wire(count, flag, suffix),
      requires:
        is_integer(count) and count >= 0 and count <= 255 and is_integer(flag) and flag >= 0 and
          flag <= 255 and is_binary(suffix),
      ensures:
        (
          wire = <<count, flag, suffix::binary>>

          OctetRecord.decode(wire, header: false) ===
            {:ok, %OctetRecord{count: count_value(count), enabled: flag_value(flag)}} and
            OctetRecord.get(wire, :count, header: false) === count_value(count) and
            OctetRecord.get(wire, :enabled, header: false) === flag_value(flag)
        ),
      proof: ~LEAN"""
      cases count <;> cases flag <;>
        simp [«payload_decode_and_get_agree_with_wire:requires/3», Erlang.erlang.«is_integer/1»,
          Erlang.erlang.«is_binary/1»] at requires
      rename_i n m
      have assumptions : 0 ≤ n ∧ n ≤ 255 ∧ 0 ≤ m ∧ m ≤ 255 ∧
          Erlang.erlang.«is_binary/1» suffix = .ok Lynx.Term.true := by
        simpa [Erlang.erlang.«is_binary/1», Lynx.Term.true, Lynx.Term.false] using requires
      have suffixBinary := assumptions.2.2.2.2
      cases suffix <;> simp [Erlang.erlang.«is_binary/1»] at suffixBinary
      rename_i bytes last valid
      have aligned : last = 0 := by
        by_cases h : last = 0
        · exact h
        · simp [h] at suffixBinary
      subst last
      rcases bytes with ⟨⟨tail⟩⟩
      let a := UInt8.ofNat n.toNat
      let b := UInt8.ofNat m.toNat
      have aValue : (a.toNat : Int) = n := by
        have small : n.toNat < 256 := by omega
        simpa [a, UInt8.toNat_ofNat, Nat.mod_eq_of_lt small] using Int.toNat_of_nonneg assumptions.1
      have bValue : (b.toNat : Int) = m := by
        have small : m.toNat < 256 := by omega
        simpa [b, UInt8.toNat_ofNat, Nat.mod_eq_of_lt small] using Int.toNat_of_nonneg assumptions.2.2.1
      have aSegment :
          Lynx.Term.Bitstring.integerSegment (.integer n) (.integer 8) 1 false =
            .ok (GridCodecProofs.wireBytes [a]) := by
        rw [← aValue]
        exact Lynx.Term.Bitstring.integerSegment_byte a
      have bSegment :
          Lynx.Term.Bitstring.integerSegment (.integer m) (.integer 8) 1 false =
            .ok (GridCodecProofs.wireBytes [b]) := by
        rw [← bValue]
        exact Lynx.Term.Bitstring.integerSegment_byte b
      have suffixSegment :
          Lynx.Term.Bitstring.binarySegment (GridCodecProofs.wireBytes tail) (.atom "all") 8 =
            .ok (GridCodecProofs.wireBytes tail) :=
        Lynx.Term.Bitstring.binarySegment_aligned _
      have appendByte (byte : UInt8) (rest : List UInt8) :
          Lynx.Term.Bitstring.append (GridCodecProofs.wireBytes [byte]) (GridCodecProofs.wireBytes rest) =
            .ok (GridCodecProofs.wireBytes (byte :: rest)) :=
        Lynx.Term.Bitstring.append_bytes [byte] rest
      have extractCount :
          Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (a :: b :: tail))
              (.integer 8) 1 false false =
            some (.integer n, GridCodecProofs.wireBytes (b :: tail)) := by
        rw [← aValue]
        first
        | exact GridCodecProofs.schemaRead_1_false_false a (b :: tail) _
        | exact Lynx.Term.Bitstring.matchInteger_byte a (b :: tail) _
      have extractFlag :
          Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (b :: tail))
              (.integer 8) 1 false false =
            some (.integer m, GridCodecProofs.wireBytes tail) := by
        rw [← bValue]
        first
        | exact GridCodecProofs.schemaRead_1_false_false b tail _
        | exact Lynx.Term.Bitstring.matchInteger_byte b tail _
      have skipNone :
          Lynx.Term.Bitstring.matchBinary (GridCodecProofs.wireBytes (a :: b :: tail)) (.integer 0) 8 =
            some (GridCodecProofs.wireBytes [], GridCodecProofs.wireBytes (a :: b :: tail)) :=
        GridCodecProofs.matchBinary_byte_prefix [] (a :: b :: tail)
      have skipCount :
          Lynx.Term.Bitstring.matchBinary (GridCodecProofs.wireBytes (a :: b :: tail)) (.integer 1) 8 =
            some (GridCodecProofs.wireBytes [a], GridCodecProofs.wireBytes (b :: tail)) :=
        GridCodecProofs.matchBinary_byte_prefix [a] (b :: tail)
      let opts : Lynx.Term := .cons (.tuple #[.atom "header", .atom "false"]) .nil
      have headerOption : Elixir.Keyword.«get/3» opts (.atom "header") (.atom "true") =
          .ok (.atom "false") := rfl
      have headerInfo : Elixir.Keyword.«get/2» opts (.atom "__gridcodec_header__") =
          .ok (.atom "nil") := rfl
      have validateOption : Elixir.Keyword.«get/3» opts (.atom "validate") (.atom "none") =
          .ok (.atom "none") := rfl
      have decodePayload (input : List UInt8) :
          Elixir.GridCodec.Lynx.OctetRecord.«decode/2» (GridCodecProofs.wireBytes input)
              opts =
            Elixir.GridCodec.Lynx.OctetRecord.«decode_payload/1» (GridCodecProofs.wireBytes input) := by
        dsimp only [opts] at headerOption headerInfo validateOption ⊢
        unfold Elixir.GridCodec.Lynx.OctetRecord.«decode/2»
        simp only [GridCodecProofs.wireBytes, headerOption, Bind.bind, Except.bind, Pure.pure, Except.pure,
          Lynx.Except.guard, Lynx.Except.tryWith_ok, Lynx.Term.getMapKeys,
          show Lynx.Term.isMember (.atom "false") [.atom "false", .atom "nil"] = .atom "true" from rfl,
          Elixir.GridCodec.Lynx.OctetRecord.«decode_payload_with_optional_header/2», headerInfo,
          Elixir.GridCodec.Lynx.OctetRecord.«__maybe_validate_decoded_result__/3», validateOption,
          show Lynx.Term.isMember (.atom "none") [.atom "false", .atom "none"] = .atom "true" from rfl]
        cases Elixir.GridCodec.Lynx.OctetRecord.«decode_payload/1»
          (.bitstring ⟨input.toArray⟩ 0 (Lynx.Term.Bitstring.valid_aligned _)) <;> rfl
      dsimp only [opts] at decodePayload
      change «payload_decode_and_get_agree_with_wire:ensures/3» (.integer n) (.integer m)
        (GridCodecProofs.wireBytes tail) = _
      simp only [«payload_decode_and_get_agree_with_wire:ensures/3», aSegment, bSegment, suffixSegment,
        appendByte, Bind.bind, Except.bind, Pure.pure, Except.pure, Lynx.Term.list,
        decodePayload, skipNone, skipCount, extractCount, extractFlag,
        Lynx.Term.Bitstring.extract_some, GridCodecProofs.matchTail_wireBytes]
      unfold Elixir.GridCodec.Lynx.OctetRecord.«decode_payload/1»
      have counted := extractCount
      have flagged := extractFlag
      have alignedTail := GridCodecProofs.matchTail_wireBytes tail
      dsimp only [GridCodecProofs.wireBytes] at counted flagged alignedTail
      simp only [GridCodecProofs.wireBytes, counted, flagged, alignedTail,
        Lynx.Term.Bitstring.extract_some, Bind.bind, Except.bind, Pure.pure, Except.pure]
      by_cases countNull : n = 255 <;> by_cases flagNull : m = 255 <;> by_cases flagZero : m = 0 <;>
        simp [«count_value/1», «flag_value/1», countNull, flagNull, flagZero,
          Erlang.erlang.«/=/2», Erlang.erlang.«=:=/2», Lynx.Term.true, Lynx.Term.false,
          Pure.pure, Except.pure] at *
      """
  end
end
