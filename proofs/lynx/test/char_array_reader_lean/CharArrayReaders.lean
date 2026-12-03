module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.CharArrayReaderTest

@[expose] public section

namespace GridCodecProofs.CharArrayReaders

open Lynx GridCodecProofs Lynx.Term.Bitstring
open Elixir.GridCodec.Lynx.CharArrayReaderTest

private def beforeNul (bytes : List UInt8) : List UInt8 :=
  bytes.takeWhile (· != 0)

private theorem prefixCases (bytes : List UInt8) :
    (beforeNul bytes = bytes ∧ 0 ∉ bytes) ∨
    ∃ suffix, bytes = beforeNul bytes ++ 0 :: suffix ∧ 0 ∉ beforeNul bytes := by
  induction bytes with
  | nil => exact Or.inl ⟨rfl, List.not_mem_nil⟩
  | cons byte bytes ih =>
    by_cases zero : byte = 0
    · subst byte
      exact Or.inr ⟨bytes, by simp [beforeNul], by simp [beforeNul]⟩
    · have consPrefix : beforeNul (byte :: bytes) = byte :: beforeNul bytes := by
        simp [beforeNul, zero]
      rw [consPrefix]
      rcases ih with ⟨whole, nonzero⟩ | ⟨suffix, shape, nonzero⟩
      · left
        simp [whole, Ne.symm zero, nonzero]
      · exact Or.inr ⟨suffix, congrArg (List.cons byte) shape, by simp [Ne.symm zero, nonzero]⟩

private theorem takePrefix (bytes : List UInt8) :
    bytes.take (beforeNul bytes).length = beforeNul bytes :=
  (List.prefix_iff_eq_take.mp (List.takeWhile_prefix _)).symm

private theorem prefixPart (bytes : List UInt8) :
    Erlang.erlang.«binary_part/3» (wireBytes bytes) (.integer 0)
      (.integer (beforeNul bytes).length) = .ok (wireBytes (beforeNul bytes)) := by
  have fits : (beforeNul bytes).length ≤ bytes.length := (List.takeWhile_sublist _).length_le
  simpa only [Int.natCast_zero, List.drop_zero, takePrefix] using
    binaryPart_wireBytes bytes 0 (beforeNul bytes).length (by simpa using fits)

private theorem prefixSize (bytes : List UInt8) (count : Nat) :
    «prefix_size/2» (wireBytes bytes) (.integer count) =
      .ok (.integer ((count + (beforeNul bytes).length : Nat) : Int)) := by
  induction bytes generalizing count with
  | nil => rw [«prefix_size/2».eq_def]; rfl
  | cons byte bytes ih =>
    have notEnd : matchEnd (wireBytes (byte :: bytes)) = false := by
      simp [matchEnd, wireBytes, bitSize, ByteArray.size]
    have byteMatch : matchInteger (wireBytes (byte :: bytes)) (.integer 8) 1 false false =
        some (.integer byte.toNat, wireBytes bytes) := matchInteger_byte byte bytes _
    have plusOne : (count : Int) + 1 = ((count + 1 : Nat) : Int) := by simp
    rw [«prefix_size/2».eq_def]
    by_cases zero : byte = 0
    · subst byte
      simp [notEnd, byteMatch, extract_some, matchTail_wireBytes, beforeNul]
    · have notZero : (byte.toNat : Int) ≠ 0 := by
        intro equal
        have byteIsZero : byte.toNat = (0 : UInt8).toNat := Int.ofNat_inj.mp equal
        exact zero (UInt8.toNat_inj.mp byteIsZero)
      simp only [notEnd, byteMatch, extract_some, matchTail_wireBytes, notZero,
        Erlang.erlang.«==/2_integers», Term.false, Lynx.Except.ok_bind,
        Erlang.erlang.«+/2», plusOne, ih]
      simp [beforeNul, zero, Nat.add_assoc]
      omega

-- The case expression is the one emitted by the shared production AST.
private def observedPrefix (field : Term) : Except Exception Term := do
  let found ← Erlang.binary.«match/2» field (wireBytes [0])
  match found with
  | .tuple ⟨[.integer 0, _]⟩ => pure (wireBytes [])
  | .tuple ⟨[position, _]⟩ => Erlang.erlang.«binary_part/3» field (.integer 0) position
  | .atom "nomatch" => pure field
  | result => .error (.error (.tuple #[.atom "case_clause", result]))

private theorem observedPrefix_wire (bytes : List UInt8) :
    observedPrefix (wireBytes bytes) = .ok (wireBytes (beforeNul bytes)) := by
  rcases prefixCases bytes with ⟨whole, absent⟩ | ⟨suffix, shape, absent⟩
  · have noMatch : Erlang.binary.«match/2» (wireBytes bytes) (wireBytes [0]) =
        .ok (.atom "nomatch") := Erlang.binary.match_absent 0 bytes absent
    simp [observedPrefix, noMatch, whole]
  · have first : Erlang.binary.«match/2» (wireBytes (beforeNul bytes ++ 0 :: suffix)) (wireBytes [0]) =
        .ok (.tuple #[.integer (beforeNul bytes).length, .integer 1]) :=
      Erlang.binary.match_first 0 (beforeNul bytes) suffix absent
    rw [← shape] at first
    unfold observedPrefix
    rw [first, Lynx.Except.ok_bind]
    cases length : (beforeNul bytes).length with
    | zero =>
      have empty : beforeNul bytes = [] := List.length_eq_zero_iff.mp length
      simp [empty]
    | succ n =>
      change Erlang.erlang.«binary_part/3» (wireBytes bytes) (.integer 0) (.integer (Int.ofNat (n + 1))) = _
      rw [Int.ofNat_eq_natCast]
      simpa only [length] using prefixPart bytes

private theorem referenceWire (bytes : List UInt8) (offset width : Nat)
    (fits : offset + width ≤ bytes.length) :
    «reference/3» (wireBytes bytes) (.integer offset) (.integer width) =
      .ok (wireBytes (beforeNul ((bytes.drop offset).take width))) := by
  have part := binaryPart_wireBytes bytes offset width fits
  have counted := prefixSize ((bytes.drop offset).take width) 0
  simp only [Int.natCast_zero, Nat.zero_add] at counted
  simp [«reference/3», part, counted, prefixPart]

theorem completeField (input offset width : Term)
    (valid : «complete_field?/3» input offset width = .ok Term.true) :
    ∃ (bytes : List UInt8) (index size : Nat),
      input = wireBytes bytes ∧ offset = .integer index ∧ width = .integer size ∧
        index + size ≤ bytes.length := by
  cases input <;> simp [«complete_field?/3», Erlang.erlang.«is_binary/1»] at valid
  rename_i storage last proof
  have aligned : last = 0 := by
    by_cases same : last = 0
    · exact same
    · simp [same] at valid
  subst last
  cases offset <;> simp [Erlang.erlang.«is_integer/1»] at valid
  rename_i index
  cases width <;> simp at valid
  rename_i size
  rcases storage with ⟨⟨bytes⟩⟩
  have bounds : 0 ≤ index ∧ 0 < size ∧ index + size ≤ (bytes.length : Int) := by
    by_cases start : 0 ≤ index <;> by_cases positive : 0 < size <;>
      simp [start, positive, Erlang.erlang.«byte_size/1», ByteArray.size] at valid ⊢ <;>
      exact valid
  obtain ⟨index, rfl⟩ := Int.eq_ofNat_of_zero_le bounds.1
  obtain ⟨size, rfl⟩ := Int.eq_ofNat_of_zero_le (Int.le_of_lt bounds.2.1)
  exact ⟨bytes, index, size, rfl, rfl, rfl, by omega⟩

theorem decoderWire (bytes : List UInt8) (width : Nat) (fits : width ≤ bytes.length) :
    «char_array_decoders_stop_at_first_nul:ensures/2» (wireBytes bytes) (.integer width) =
      .ok Term.true := by
  have part := binaryPart_wireBytes bytes 0 width (by simpa using fits)
  have reference := referenceWire bytes 0 width (by simpa using fits)
  simp only [Int.natCast_zero, List.drop_zero] at part reference
  have actual : «decode/2» (wireBytes bytes) (.integer width) =
      .ok (wireBytes (beforeNul (bytes.take width))) := by
    simp only [«decode/2», part, Lynx.Except.ok_bind]
    exact observedPrefix_wire (bytes.take width)
  simp [«char_array_decoders_stop_at_first_nul:ensures/2», actual, reference]

theorem getterWire (bytes : List UInt8) (offset width : Nat) (fits : offset + width ≤ bytes.length) :
    «char_array_getters_stop_at_first_nul:ensures/3»
      (wireBytes bytes) (.integer offset) (.integer width) = .ok Term.true := by
  let rest := bytes.drop offset
  have skipped := matchBinary_wireBytes bytes offset (by omega)
  have selected := matchBinary_wireBytes rest width (by simp [rest]; omega)
  have tail := matchTail_wireBytes (rest.drop width)
  have actual : «get/3» (wireBytes bytes) (.integer offset) (.integer width) =
      .ok (wireBytes (beforeNul (rest.take width))) := by
    change matchBinary (wireBytes bytes) (.integer offset) 8 =
      some (wireBytes (bytes.take offset), wireBytes rest) at skipped
    simp only [«get/3», skipped, selected, extract_some, tail]
    exact observedPrefix_wire (rest.take width)
  simp [«char_array_getters_stop_at_first_nul:ensures/3», actual, referenceWire _ _ _ fits, rest]

end GridCodecProofs.CharArrayReaders
