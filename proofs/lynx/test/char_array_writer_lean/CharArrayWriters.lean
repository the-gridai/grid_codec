module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.CharArrayWriterTest

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.CharArrayWriters

open Lynx GridCodecProofs Lynx.Term.Bitstring
open Elixir.GridCodec.Lynx.CharArrayWriterTest

private def fitted (bytes : List UInt8) (width : Nat) : List UInt8 :=
  bytes.take width ++ List.replicate (width - bytes.length) 0

private theorem fittedLength (bytes : List UInt8) (width : Nat) :
    (fitted bytes width).length = width := by
  simp [fitted]
  omega

private theorem byteSegment (bytes : List UInt8) :
    binarySegment (wireBytes bytes) (.atom "all") 8 = .ok (wireBytes bytes) :=
  binarySegment_aligned _

private theorem appendBytes (left right : List UInt8) :
    append (wireBytes left) (wireBytes right) = .ok (wireBytes (left ++ right)) :=
  append_bytes left right

private theorem fixedSegment (bytes : List UInt8) :
    binarySegment (wireBytes bytes) (.integer bytes.length) 8 = .ok (wireBytes bytes) := by
  let storage : ByteArray := ⟨bytes.toArray⟩
  have length : bitSize storage 0 = bytes.length * 8 := by
    simp [bitSize, storage, ByteArray.size]
    intro empty
    simp [empty]
  have bits : (toBits storage 0).length = bytes.length * 8 := by
    simpa [storage, ByteArray.size] using aligned_bit_length storage
  change binarySegment (.bitstring storage 0 (valid_aligned _)) (.integer bytes.length) 8 = _
  have packed : ofBits (toBits storage 0) = wireBytes bytes := ofBits_wireBytes bytes
  simp [binarySegment, length, ← bits, packed]

private theorem zeroBits (width : Nat) :
    ofBits (integerBits 0 (width * 8) false) = wireBytes (List.replicate width 0) := by
  induction width with
  | zero => rfl
  | succ width ih =>
    rw [Nat.succ_mul, integerBits_add, show (0 : Int) >>> 8 = 0 from rfl, List.replicate_succ']
    have step := append_bits (integerBits 0 (width * 8) false) (integerBits 0 8 false)
    rw [ih] at step
    change append (wireBytes (List.replicate width 0)) (wireBytes [0]) = _ at step
    rw [appendBytes] at step
    exact (Except.ok.inj step).symm

private theorem zeroSegment (width : Nat) :
    integerSegment (.integer 0) (.integer ((width : Int) * 8)) 1 false =
      .ok (wireBytes (List.replicate width 0)) := by
  have widthBits : (width : Int) * 8 = ((width * 8 : Nat) : Int) := by simp
  rw [widthBits, integerSegment_bits, zeroBits]

private theorem zeroOctets (count : Nat) :
    «zero_octets/1» (.integer count) = .ok (wireBytes (List.replicate count 0)) := by
  induction count with
  | zero =>
    change «zero_octets/1» (.integer 0) = _
    rw [«zero_octets/1».eq_def]
    rfl
  | succ count ih =>
    rw [«zero_octets/1».eq_def]
    change (do
      let remaining ← Erlang.erlang.«-/2» (.integer ((count + 1 : Nat) : Int)) (.integer 1)
      let rest ← «zero_octets/1» remaining
      Except.bind (integerSegment (.integer 0) (.integer 8) 1 false) fun octet =>
        Except.bind (binarySegment rest (.atom "all") 8) (append octet)) = _
    have zeroByte : integerSegment (.integer 0) (.integer 8) 1 false = .ok (wireBytes [0]) := rfl
    simp only [Erlang.erlang.«-/2», Int.natCast_succ, Int.add_sub_cancel, Lynx.Except.ok_bind,
      ih, zeroByte, byteSegment, Except.bind, appendBytes, List.singleton_append, List.replicate_succ]

private theorem prefixPart (bytes : List UInt8) (width : Nat) (fits : width ≤ bytes.length) :
    Erlang.erlang.«binary_part/3» (wireBytes bytes) (.integer 0) (.integer width) =
      .ok (wireBytes (bytes.take width)) := by
  simpa only [Int.natCast_zero, List.drop_zero] using binaryPart_wireBytes bytes 0 width (by simpa using fits)

private theorem byteWidth (bytes : List UInt8) (width : Nat) :
    binarySegment (wireBytes (fitted bytes width)) (.integer width) 8 =
      .ok (wireBytes (fitted bytes width)) := by
  simpa only [fittedLength] using fixedSegment (fitted bytes width)

private theorem referenceBytes (bytes : List UInt8) (width : Nat) :
    «reference/2» (wireBytes bytes) (.integer width) = .ok (wireBytes (fitted bytes width)) := by
  have size := byteSize_wireBytes bytes
  simp only [wireBytes] at size
  by_cases pad : bytes.length < width
  · have diff : (width : Int) - (bytes.length : Int) = ((width - bytes.length : Nat) : Int) := by omega
    have zeros := zeroOctets (width - bytes.length)
    have joined := appendBytes bytes (List.replicate (width - bytes.length) 0)
    simp [wireBytes] at zeros joined
    simp [«reference/2», wireBytes, size, pad, diff, zeros, binarySegment_aligned, Except.bind,
      joined, fitted, List.take_of_length_le (by omega : bytes.length ≤ width)]
  · have part := prefixPart bytes width (by omega)
    simp only [wireBytes] at part
    simp [«reference/2», wireBytes, size, pad, part, fitted, show width - bytes.length = 0 by omega]

private theorem directTruncate (bytes : List UInt8) (width : Nat) :
    «direct_truncate/2» (wireBytes bytes) (.integer width) = .ok (wireBytes (fitted bytes width)) := by
  have size := byteSize_wireBytes bytes
  simp only [wireBytes] at size
  by_cases eq : bytes.length = width
  · simp [«direct_truncate/2», wireBytes, size, eq, fitted, List.take_of_length_le (by omega : bytes.length ≤ width)]
  have different : (bytes.length : Int) ≠ (width : Int) := by omega
  by_cases pad : bytes.length < width
  · have diff : (width : Int) - (bytes.length : Int) = ((width - bytes.length : Nat) : Int) := by omega
    have zeros := zeroSegment (width - bytes.length)
    have joined := appendBytes bytes (List.replicate (width - bytes.length) 0)
    simp [wireBytes] at zeros joined
    simp [«direct_truncate/2», wireBytes, size, different, pad,
      diff, zeros, binarySegment_aligned, Except.bind, joined, fitted,
      List.take_of_length_le (by omega : bytes.length ≤ width)]
  · have part := prefixPart bytes width (by omega)
    simp only [wireBytes] at part
    simp [«direct_truncate/2», wireBytes, size, different, pad, part, fitted,
      show width - bytes.length = 0 by omega]

private theorem directStrict (bytes : List UInt8) (width : Nat) (fits : bytes.length ≤ width) :
    «direct_strict/2» (wireBytes bytes) (.integer width) = .ok (wireBytes (fitted bytes width)) := by
  have size := byteSize_wireBytes bytes
  simp only [wireBytes] at size
  by_cases eq : bytes.length = width
  · simp [«direct_strict/2», wireBytes, size, eq, fitted, List.take_of_length_le fits]
  · have pad : bytes.length < width := by omega
    have different : (bytes.length : Int) ≠ (width : Int) := by omega
    have diff : (width : Int) - (bytes.length : Int) = ((width - bytes.length : Nat) : Int) := by omega
    have zeros := zeroSegment (width - bytes.length)
    have joined := appendBytes bytes (List.replicate (width - bytes.length) 0)
    simp [wireBytes] at zeros joined
    simp [«direct_strict/2», wireBytes, size, different, pad,
      diff, zeros, binarySegment_aligned, Except.bind, joined, fitted, List.take_of_length_le fits]

private theorem inputDomain (input size : Term) (checked : «input?/2» input size = .ok Term.true) :
    ∃ (entries : List (Term × Term)) (width : Nat), input = .map entries ∧ size = .integer width := by
  simp only [«input?/2», Term.true, Lynx.Except.andAlso_eq_true] at checked
  obtain ⟨⟨mapped, integral⟩, positive⟩ := checked
  cases input <;> simp [Erlang.erlang.«is_map/1», Term.true, Term.false] at mapped
  rename_i entries
  cases size <;> simp [Erlang.erlang.«is_integer/1», Term.true, Term.false] at integral
  rename_i length
  have above : 0 < length := by
    by_cases yes : 0 < length
    · exact yes
    · simp [yes, Term.false] at positive
  obtain ⟨width, rfl⟩ := Int.eq_ofNat_of_zero_le (by omega : 0 ≤ length)
  exact ⟨entries, width, rfl, rfl⟩

private theorem termBytes (value : Term) (aligned : Erlang.erlang.«is_binary/1» value = .ok Term.true) :
    ∃ bytes, value = wireBytes bytes := by
  cases value <;> simp [Erlang.erlang.«is_binary/1», Term.true, Term.false] at aligned
  rename_i storage last valid
  have zero : last = 0 := by
    by_cases same : last = 0
    · exact same
    · simp [same] at aligned
  subst last
  rcases storage with ⟨⟨bytes⟩⟩
  exact ⟨bytes, rfl⟩

private theorem supportedValue (value : Term) (checked : «supported?/1» value = .ok Term.true) :
    value = .atom "nil" ∨ ∃ bytes, value = wireBytes bytes := by
  unfold «supported?/1» at checked
  split at checked
  · exact Or.inl rfl
  · exact Or.inr (termBytes _ checked)

private theorem inRangeValue (value : Term) (width : Nat)
    (checked : «in_range?/2» value (.integer width) = .ok Term.true) :
    value = .atom "nil" ∨ ∃ bytes, value = wireBytes bytes ∧ bytes.length ≤ width := by
  unfold «in_range?/2» at checked
  split at checked
  · exact Or.inl rfl
  · simp only [Term.true, Lynx.Except.andAlso_eq_true] at checked
    obtain ⟨binary, size⟩ := checked
    obtain ⟨bytes, rfl⟩ := termBytes _ binary
    refine Or.inr ⟨bytes, rfl, ?_⟩
    by_cases fits : bytes.length ≤ width
    · exact fits
    · simp [byteSize_wireBytes, fits, Term.false] at size

-- Both the direct and the field template emit the same octets. The field
-- wrapper then selects its exact width from those octets.
local macro "finishNullWriter " width:term " with " ensures:ident combined:ident direct:ident
    field:ident : tactic => `(tactic|
  (have zeros := zeroSegment $width
   have reference := zeroOctets $width
   have fieldWidth := fixedSegment (List.replicate $width 0)
   simp only [List.length_replicate] at fieldWidth
   unfold $ensures $combined $direct $field «expected/2»
   simp [«reference/2», Term.getMapKeys_single, *]))

local macro "finishBinaryWriter " entries:term ", " bytes:term ", " width:term " using " result:term
    " with " ensures:ident combined:ident direct:ident field:ident : tactic => `(tactic|
  (have encoded := $result
   have selectedResult : $field (.map $entries) (.integer $width) = (do
      let value ← ($direct (wireBytes $bytes) (.integer $width))
      binarySegment value (.integer $width) 8) := by
     unfold $field $direct
     simp [Term.getMapKeys_single, wireBytes, *]
   have reference := referenceBytes $bytes $width
   unfold $ensures $combined «expected/2»
   simp [Term.getMapKeys_single, selectedResult, byteWidth, *]))

theorem truncateWriters (data size : Term)
    (valid : «char_array_truncating_writers_emit_exact_width:requires/2» data size = .ok Term.true) :
    «char_array_truncating_writers_emit_exact_width:ensures/2» data size = .ok Term.true := by
  simp only [«char_array_truncating_writers_emit_exact_width:requires/2», Term.true,
    Lynx.Except.andAlso_eq_true] at valid
  obtain ⟨entries, width, rfl, rfl⟩ := inputDomain _ _ valid.1
  cases lookup : Term.mapLookup entries (.atom "value") with
  | none =>
    finishNullWriter width with «char_array_truncating_writers_emit_exact_width:ensures/2»
      «truncate/2» «direct_truncate/2» «field_truncate/2»
  | some value =>
    have supports : «supported?/1» value = .ok Term.true := by
      simpa [Term.getMapKeys_single, lookup, Term.true] using valid.2
    rcases supportedValue _ supports with rfl | ⟨bytes, rfl⟩
    · finishNullWriter width with «char_array_truncating_writers_emit_exact_width:ensures/2»
        «truncate/2» «direct_truncate/2» «field_truncate/2»
    · finishBinaryWriter entries, bytes, width using (directTruncate bytes width)
        with «char_array_truncating_writers_emit_exact_width:ensures/2» «truncate/2»
        «direct_truncate/2» «field_truncate/2»

theorem strictWriters (data size : Term)
    (valid : «char_array_strict_writers_pad_every_in_range_field:requires/2» data size = .ok Term.true) :
    «char_array_strict_writers_pad_every_in_range_field:ensures/2» data size = .ok Term.true := by
  simp only [«char_array_strict_writers_pad_every_in_range_field:requires/2», Term.true,
    Lynx.Except.andAlso_eq_true] at valid
  obtain ⟨entries, width, rfl, rfl⟩ := inputDomain _ _ valid.1
  cases lookup : Term.mapLookup entries (.atom "value") with
  | none =>
    finishNullWriter width with «char_array_strict_writers_pad_every_in_range_field:ensures/2»
      «strict/2» «direct_strict/2» «field_strict/2»
  | some value =>
    have supports : «in_range?/2» value (.integer width) = .ok Term.true := by
      simpa [Term.getMapKeys_single, lookup, Term.true] using valid.2
    rcases inRangeValue _ _ supports with rfl | ⟨bytes, rfl, fits⟩
    · finishNullWriter width with «char_array_strict_writers_pad_every_in_range_field:ensures/2»
        «strict/2» «direct_strict/2» «field_strict/2»
    · finishBinaryWriter entries, bytes, width using (directStrict bytes width fits)
        with «char_array_strict_writers_pad_every_in_range_field:ensures/2» «strict/2»
        «direct_strict/2» «field_strict/2»

private def decimalBytes (n : Int) : List UInt8 := n.repr.toByteArray.data.toList

private theorem decimalSegment (n : Int) :
    Erlang.erlang.«integer_to_binary/1» (.integer n) = .ok (wireBytes (decimalBytes n)) := rfl

private theorem sizePrefix :
    integerSegment (.integer 1692665872704436665331455536424992) (.integer 112) 1 false =
      .ok (wireBytes "String length ".toUTF8.data.toList) := by cbv

private theorem limitPrefix :
    integerSegment (.integer 13327092890432802983799810026965321301207983739757425222757935136)
      (.integer 216) 1 false = .ok (wireBytes " exceeds char array length ".toUTF8.data.toList) := by cbv

private theorem argumentErrorFields (message : Term) :
    Term.getMapKeys [.atom "__struct__", .atom "message"]
        (.map [(.atom "message", message), (.atom "__exception__", .atom "true"),
          (.atom "__struct__", .atom "Elixir.ArgumentError")]) =
      [.atom "Elixir.ArgumentError", message] := rfl

theorem overflowWriters (data size : Term)
    (valid : «char_array_strict_writers_reject_every_oversized_field:requires/2» data size = .ok Term.true) :
    «char_array_strict_writers_reject_every_oversized_field:ensures/2» data size = .ok Term.true := by
  simp only [«char_array_strict_writers_reject_every_oversized_field:requires/2», Term.true,
    Lynx.Except.andAlso_eq_true] at valid
  obtain ⟨entries, width, rfl, rfl⟩ := inputDomain _ _ valid.1
  cases lookup : Term.mapLookup entries (.atom "value") with
  | none =>
    have check : «too_long?/2» (.atom "nil") (.integer width) = .ok Term.true := by
      simpa [Term.getMapKeys_single, lookup, Term.true] using valid.2
    simp [«too_long?/2», Erlang.erlang.«is_binary/1», Lynx.Except.andAlso, Term.true, Term.false] at check
  | some value =>
    have check : «too_long?/2» value (.integer width) = .ok Term.true := by
      simpa [Term.getMapKeys_single, lookup, Term.true] using valid.2
    simp only [«too_long?/2», Term.true, Lynx.Except.andAlso_eq_true] at check
    obtain ⟨bytes, rfl⟩ := termBytes _ check.1
    have comparison := check.2
    have long : width < bytes.length := by
      by_cases long : width < bytes.length
      · exact long
      · simp [byteSize_wireBytes, long, Term.false] at comparison
    have notEqual : (bytes.length : Int) ≠ width := by omega
    have notShort : ¬ bytes.length < width := by omega
    have size := byteSize_wireBytes bytes
    simp only [wireBytes] at size
    unfold «char_array_strict_writers_reject_every_oversized_field:ensures/2»
      «overflow_outcomes/2» «direct_outcome/2» «field_outcome/2»
      «overflow_reference/2» «direct_strict/2» «field_strict/2»
    simp only [Term.getMapKeys_single, lookup, Option.toList]
    simp [wireBytes, size, notEqual, notShort, Lynx.Except.tryWith, Lynx.Exception.classTerm,
      Lynx.Exception.reason]
    simp [decimalSegment, sizePrefix, limitPrefix, byteSegment, appendBytes, argumentErrorFields,
      Except.bind]

end GridCodecProofs.CharArrayWriters
