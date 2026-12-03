defmodule GridCodec.Lynx.BinaryCopyTest do
  use ExUnit.Case
  use Lynx.Case

  require GridCodec.Lynx.CopyRecord, as: CopyRecord

  alias GridCodec.Binary

  # 2^60 bytes: OTP's :binary.copy/1 raises system_limit from this size on.
  @copy_limit 1_152_921_504_606_846_976

  def trace(input), do: CopyRecord.get(input, :trace)
  def trace_copy(input), do: CopyRecord.get(input, :trace, copy: true)
  def symbol(input), do: CopyRecord.get(input, :symbol)
  def symbol_copy(input), do: CopyRecord.get(input, :symbol, copy: true)

  test "copies keep values on the BEAM" do
    record = %CopyRecord{trace: <<1::128>>, symbol: "AB", count: 7}
    {:ok, wire} = CopyRecord.encode(record)

    assert trace_copy(wire) === trace(wire)
    assert symbol_copy(wire) === symbol(wire)
    assert Binary.detach(record) === record
    assert Binary.copy_field(nil) === nil
    assert Binary.copy_field("ab") === "ab"
    assert Binary.copy_field(5) === 5
  end

  laws "binary copies", options: [maxRecDepth: 8192] do
    prelude "lean"

    cutoff_impls(Enumerable, except: [List, Map])

    law copy_field_keeps_every_value(value),
      requires: not is_binary(value) or byte_size(value) < @copy_limit,
      expects: Binary.copy_field(value) === value,
      proof: ~LEAN"""
      unfold «copy_field_keeps_every_value:ensures/1»
      cases value
      case bitstring storage last valid =>
        by_cases aligned : last = 0
        · subst last
          rcases storage with ⟨⟨bytes⟩⟩
          have small : bytes.length < 2 ^ 60 := by
            simp [«copy_field_keeps_every_value:requires/1», Erlang.erlang.«is_binary/1»,
              Erlang.erlang.«not/1», Erlang.erlang.«byte_size/1», Erlang.erlang.«</2»,
              ByteArray.size] at requires
            have := Int.compare_eq_lt.mp requires
            omega
          simp [Elixir.GridCodec.Binary.«copy_field/1», Erlang.binary.copy_binary bytes small,
            Erlang.erlang.«=:=/2_self»]
        · simp [Elixir.GridCodec.Binary.«copy_field/1», aligned, Erlang.erlang.«=:=/2_self»]
      all_goals
        simp only [Elixir.GridCodec.Binary.«copy_field/1»]
        first
          | (simp [Erlang.erlang.«=:=/2_self»]; done)
          | split <;> simp_all [Erlang.erlang.«=:=/2_self»]
      """

    law copying_getters_return_the_same_fields(input),
      requires: is_binary(input) and byte_size(input) >= 32 and byte_size(input) < @copy_limit,
      expects: trace_copy(input) === trace(input) and symbol_copy(input) === symbol(input),
      proof: ~LEAN"""
      cases input <;>
        simp [«copying_getters_return_the_same_fields:requires/1», Erlang.erlang.«is_binary/1»]
          at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨bytes⟩⟩
      have size : 32 ≤ bytes.length ∧ bytes.length < 2 ^ 60 := by
        simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», Erlang.erlang.«</2»,
          ByteArray.size] at requires
        obtain ⟨lower, upper⟩ := requires
        have below := Int.compare_eq_lt.mp upper
        have above : ¬ (bytes.length : Int) < 32 := fun less => lower (Int.compare_eq_lt.mpr less)
        omega
      change «copying_getters_return_the_same_fields:ensures/1» (GridCodecProofs.wireBytes bytes) = _
      let traceRest := bytes.drop 8
      let traceField := traceRest.take 16
      let symbolRest := bytes.drop 24
      let symbolField := symbolRest.take 4
      have skipTrace : Lynx.Term.Bitstring.matchBinary (GridCodecProofs.wireBytes bytes)
          (.integer 8) 8 = some (GridCodecProofs.wireBytes (bytes.take 8),
            GridCodecProofs.wireBytes traceRest) :=
        GridCodecProofs.matchBinary_wireBytes bytes 8 (by omega)
      have readTrace : Lynx.Term.Bitstring.matchBinary (GridCodecProofs.wireBytes traceRest)
          (.integer 16) 8 = some (GridCodecProofs.wireBytes traceField,
            GridCodecProofs.wireBytes (traceRest.drop 16)) :=
        GridCodecProofs.matchBinary_wireBytes traceRest 16 (by simp [traceRest]; omega)
      have skipSymbol : Lynx.Term.Bitstring.matchBinary (GridCodecProofs.wireBytes bytes)
          (.integer 24) 8 = some (GridCodecProofs.wireBytes (bytes.take 24),
            GridCodecProofs.wireBytes symbolRest) :=
        GridCodecProofs.matchBinary_wireBytes bytes 24 (by omega)
      have readSymbol : Lynx.Term.Bitstring.matchBinary (GridCodecProofs.wireBytes symbolRest)
          (.integer 4) 8 = some (GridCodecProofs.wireBytes symbolField,
            GridCodecProofs.wireBytes (symbolRest.drop 4)) :=
        GridCodecProofs.matchBinary_wireBytes symbolRest 4 (by simp [symbolRest]; omega)
      have traceSmall : traceField.length < 2 ^ 60 := by simp [traceField]; omega
      have symbolSmall : (GridCodecProofs.beforeNul symbolField).length < 2 ^ 60 := by
        have := GridCodecProofs.beforeNul_length_le symbolField
        simp [symbolField] at this ⊢
        omega
      have symbolGet : «symbol/1» (GridCodecProofs.wireBytes bytes) =
          .ok (GridCodecProofs.wireBytes (GridCodecProofs.beforeNul symbolField)) := by
        simp only [«symbol/1», skipSymbol, readSymbol, Lynx.Term.Bitstring.extract_some,
          GridCodecProofs.matchTail_wireBytes]
        exact GridCodecProofs.nulPrefix_wire symbolField
      have symbolCopy : «symbol_copy/1» (GridCodecProofs.wireBytes bytes) =
          .ok (GridCodecProofs.wireBytes (GridCodecProofs.beforeNul symbolField)) := by
        simp only [«symbol_copy/1», skipSymbol, readSymbol, Lynx.Term.Bitstring.extract_some,
          GridCodecProofs.matchTail_wireBytes]
        refine (congrArg (· >>= _)
          (GridCodecProofs.nulPrefix_wire symbolField :
            GridCodecProofs.nulPrefix (GridCodecProofs.wireBytes symbolField) = _)).trans ?_
        show Erlang.binary.«copy/1» (GridCodecProofs.wireBytes _) = _
        exact GridCodecProofs.copy_wireBytes _ symbolSmall
      unfold «copying_getters_return_the_same_fields:ensures/1» «trace/1» «trace_copy/1»
      simp only [symbolGet, symbolCopy, skipTrace, readTrace, Lynx.Term.Bitstring.extract_some,
        GridCodecProofs.matchTail_wireBytes, Erlang.erlang.«==/2»]
      split <;>
        simp [Lynx.Term.true, Lynx.Term.false, GridCodecProofs.wireBytes,
          Erlang.binary.copy_binary _ traceSmall, Erlang.erlang.«=:=/2_self»]
      """
  end
end
