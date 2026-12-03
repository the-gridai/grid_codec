module

public import WireIntegerBits
public import Elixir.GridCodec.Lynx.WideIntegerTest

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs

open Lynx Lynx.Term.Bitstring
open Elixir.GridCodec.Lynx.WideIntegerTest
open Elixir.GridCodec.Types

private theorem notEnd_octets (byte : UInt8) (tail : List UInt8) :
    matchEnd (wireBytes (byte :: tail)) = false := by
  simp [matchEnd, wireBytes, bitSize, ByteArray.size]

private theorem referenceLittle (bytes : List UInt8) :
    «little/1» (wireBytes bytes) = .ok (.integer (littleOctets bytes)) := by
  induction bytes with
  | nil => rw [«little/1».eq_def]; rfl
  | cons byte tail ih =>
    have matched : matchInteger (wireBytes (byte :: tail)) (.integer 8) 1 false false =
        some (.integer byte.toNat, wireBytes tail) := matchInteger_byte byte tail _
    rw [«little/1».eq_def]
    simp [notEnd_octets, matched, extract_some, matchTail_wireBytes, ih, littleOctets]

private theorem referenceBig (bytes : List UInt8) (acc : Nat) :
    «big/2» (wireBytes bytes) (.integer acc) =
      .ok (.integer ((bytes.foldl (fun (value : Nat) byte => value * 256 + byte.toNat) acc : Nat) : Int)) := by
  induction bytes generalizing acc with
  | nil => rw [«big/2».eq_def]; rfl
  | cons byte tail ih =>
    have matched : matchInteger (wireBytes (byte :: tail)) (.integer 8) 1 false false =
        some (.integer byte.toNat, wireBytes tail) := matchInteger_byte byte tail _
    rw [«big/2».eq_def]
    simp only [notEnd_octets, matched, extract_some, matchTail_wireBytes, Erlang.erlang.«*/2»,
      Erlang.erlang.«+/2», Lynx.Except.ok_bind, List.foldl_cons]
    have accumulated : (256 : Int) * (acc : Int) + (byte.toNat : Int) =
        ((acc * 256 + byte.toNat : Nat) : Int) := by simp; omega
    rw [accumulated, ih]

private theorem referenceBigZero (bytes : List UInt8) :
    «big/2» (wireBytes bytes) (.integer 0) = .ok (.integer (bigOctets bytes)) :=
  referenceBig bytes 0

private theorem readUnsigned (field tail : List UInt8) (size : Nat) (exactWidth : field.length = size) :
    matchInteger (wireBytes (field ++ tail)) (.integer (size * 8 : Nat)) 1 false true =
      some (.integer (littleOctets field), wireBytes tail) ∧
    matchInteger (wireBytes (field ++ tail)) (.integer (size * 8 : Nat)) 1 false false =
      some (.integer (bigOctets field), wireBytes tail) := by
  exact ⟨matchInteger_wireOctets field tail size exactWidth false true,
    matchInteger_wireOctets field tail size exactWidth false false⟩

private theorem sameOctetEndianness (field : List UInt8) (exactWidth : field.length = 1) :
    bigOctets field = littleOctets field := by
  rcases field with _ | ⟨byte, _ | ⟨b, bs⟩⟩ <;> simp_all [bigOctets, littleOctets]

def integerByteWidth (width : Nat) : Prop := width = 1 ∨ width = 2 ∨ width = 4 ∨ width = 8

theorem integerInput (input offset size : Term)
    (complete : «complete_word?/3» input offset size = .ok Term.true) :
    ∃ (bytes : List UInt8) (index width : Nat),
      input = wireBytes bytes ∧ offset = .integer index ∧ size = .integer width ∧
        integerByteWidth width ∧ index + width ≤ bytes.length := by
  cases input <;> simp [«complete_word?/3», Erlang.erlang.«is_binary/1»] at complete
  rename_i storage last valid
  have aligned : last = 0 := by
    by_cases aligned : last = 0
    · exact aligned
    · simp [aligned] at complete
  subst last
  cases offset <;> simp [Erlang.erlang.«is_integer/1»] at complete
  rename_i index
  cases size <;> simp at complete
  rename_i width
  rcases storage with ⟨⟨bytes⟩⟩
  have supported : width = 1 ∨ width = 2 ∨ width = 4 ∨ width = 8 := by
    by_cases octet : width = 1
    · exact Or.inl octet
    by_cases word : width = 2
    · exact Or.inr (Or.inl word)
    by_cases dword : width = 4
    · exact Or.inr (Or.inr (Or.inl dword))
    by_cases qword : width = 8
    · exact Or.inr (Or.inr (Or.inr qword))
    · simp [octet, word, dword, qword] at complete
  have bounds : 0 ≤ index ∧ index + width ≤ (bytes.length : Int) := by
    rcases supported with rfl | rfl | rfl | rfl <;>
      by_cases positive : 0 ≤ index <;>
      simp [positive, Erlang.erlang.«byte_size/1», ByteArray.size] at complete ⊢ <;>
      exact complete
  have nonnegative : 0 ≤ width := by rcases supported with rfl | rfl | rfl | rfl <;> decide
  obtain ⟨index, rfl⟩ := Int.eq_ofNat_of_zero_le bounds.1
  refine ⟨bytes, index, width.toNat, rfl, rfl, ?_, ?_, by omega⟩
  · rw [Int.toNat_of_nonneg nonnegative]
  · rcases supported with rfl | rfl | rfl | rfl <;> simp [integerByteWidth]

theorem read_unsigned_wire (bytes : List UInt8) (offset size : Nat) (width : integerByteWidth size)
    (fits : offset + size ≤ bytes.length) :
    «unsigned_integer_getters_agree_with_wire_arithmetic:ensures/3»
      (wireBytes bytes) (.integer offset) (.integer size) = .ok Term.true := by
  obtain ⟨skipped, _, sliced⟩ := wire_slice bytes, offset, size
  simp only [Int.toNat_natCast] at skipped sliced
  have fieldWidth : ((bytes.drop offset).take size).length = size := by
    simp only [List.length_take, List.length_drop]
    omega
  obtain ⟨matchedLE, matchedBE⟩ := readUnsigned ((bytes.drop offset).take size)
    ((bytes.drop offset).drop size) size fieldWidth
  let field := (bytes.drop offset).take size
  let tail := (bytes.drop offset).drop size
  change field.length = size at fieldWidth
  have joined : field ++ tail = bytes.drop offset := List.take_append_drop _ _
  rw [← joined] at skipped
  change Erlang.erlang.«binary_part/3» _ _ _ = .ok (wireBytes field) at sliced
  change matchInteger (wireBytes (field ++ tail)) _ _ _ _ =
    some (.integer (littleOctets field), wireBytes tail) at matchedLE
  change matchInteger (wireBytes (field ++ tail)) _ _ _ _ =
    some (.integer (bigOctets field), wireBytes tail) at matchedBE
  have tailOK : matchTail (wireBytes tail) (.atom "all") 8 = true := matchTail_wireBytes tail
  have littleRef := referenceLittle field
  have bigRef := referenceBigZero field
  unfold «unsigned_integer_getters_agree_with_wire_arithmetic:ensures/3» «unsigned_readers/3»
  unfold integerByteWidth at width
  rcases width with rfl | rfl | rfl | rfl
  all_goals simp [wireBytes] at skipped matchedLE matchedBE tailOK sliced littleRef bigRef
  all_goals simp only [«decode_unsigned_little/3», «decode_unsigned_big/3»]
  · have same := sameOctetEndianness field fieldWidth
    simp [«unsigned/3», «unsigned_reference/3», «half/1», U8.«get_value/3»,
      wireBytes, skipped, matchedBE, tailOK, extract_some, sliced,
      littleRef, bigRef, «unsigned_value/2», same]
    by_cases nullCode : (littleOctets field : Int) = 255 <;> simp [nullCode]
  · simp [«unsigned/3», «unsigned_reference/3», «half/1», U16.«get_value/3»,
      wireBytes, skipped, matchedLE, matchedBE, tailOK, extract_some, sliced,
      littleRef, bigRef, «unsigned_value/2»]
    by_cases low : (littleOctets field : Int) = 65535 <;>
      by_cases high : (bigOctets field : Int) = 65535 <;> simp [low, high]
  · simp [«unsigned/3», «unsigned_reference/3», «half/1», U32.«get_value/3»,
      wireBytes, skipped, matchedLE, matchedBE, tailOK, extract_some, sliced,
      littleRef, bigRef, «unsigned_value/2»]
    by_cases low : (littleOctets field : Int) = 4294967295 <;>
      by_cases high : (bigOctets field : Int) = 4294967295 <;> simp [low, high]
  · simp [«unsigned/3», «unsigned_reference/3», «half/1», U64.«get_value/3»,
      wireBytes, skipped, matchedLE, matchedBE, tailOK, extract_some, sliced,
      littleRef, bigRef, «unsigned_value/2»]
    by_cases low : (littleOctets field : Int) = 18446744073709551615 <;>
      by_cases high : (bigOctets field : Int) = 18446744073709551615 <;> simp [low, high]

private def signedInteger (raw boundary : Nat) : Int :=
  if boundary ≤ raw then (raw : Int) - 2 * (boundary : Int) else (raw : Int)

private def signedResult (raw boundary : Nat) : Term :=
  if raw = boundary then .atom "nil" else .integer (signedInteger raw boundary)

private theorem signedReferenceValue (raw boundary : Nat) :
    «signed_value/2» (.integer raw) (.integer boundary) = .ok (signedResult raw boundary) := by
  by_cases equal : raw = boundary
  · simp [«signed_value/2», signedResult, equal]
  · have different : (raw : Int) ≠ (boundary : Int) := by exact_mod_cast equal
    by_cases upper : boundary < raw
    · have below : boundary ≤ raw := by omega
      simp [«signed_value/2», signedResult, signedInteger, equal, different, upper, below]
    · have below : ¬boundary ≤ raw := by omega
      simp [«signed_value/2», signedResult, signedInteger, equal, different, upper, below]

private theorem signedNull (raw boundary : Nat) :
    signedInteger raw boundary = -(boundary : Int) ↔ raw = boundary := by
  unfold signedInteger
  split <;> omega

private theorem readSigned (field tail : List UInt8) (size : Nat) (exactWidth : field.length = size)
    (positive : 0 < size) :
    let boundary : Nat := 2 ^ (size * 8 - 1)
    matchInteger (wireBytes (field ++ tail)) (.integer (size * 8 : Nat)) 1 true true =
      some (.integer (signedInteger (littleOctets field) boundary), wireBytes tail) ∧
    matchInteger (wireBytes (field ++ tail)) (.integer (size * 8 : Nat)) 1 true false =
      some (.integer (signedInteger (bigOctets field) boundary), wireBytes tail) := by
  have bits : 0 < size * 8 := by omega
  have modulus : (2 : Int) ^ (size * 8) = 2 * (2 : Int) ^ (size * 8 - 1) := by
    conv => lhs; rw [show size * 8 = (size * 8 - 1) + 1 by omega]
    rw [Int.pow_succ, Int.mul_comm]
  have first := matchInteger_wireOctets field tail size exactWidth true true
  have second := matchInteger_wireOctets field tail size exactWidth true false
  simp [bits, signedInteger, modulus] at first second ⊢
  exact ⟨first, second⟩

theorem read_signed_wire (bytes : List UInt8) (offset size : Nat) (width : integerByteWidth size)
    (fits : offset + size ≤ bytes.length) :
    «signed_integer_getters_agree_with_twos_complement:ensures/3»
      (wireBytes bytes) (.integer offset) (.integer size) = .ok Term.true := by
  have positive : 0 < size := by unfold integerByteWidth at width; omega
  obtain ⟨skipped, _, sliced⟩ := wire_slice bytes, offset, size
  simp only [Int.toNat_natCast] at skipped sliced
  have fieldWidth : ((bytes.drop offset).take size).length = size := by
    simp only [List.length_take, List.length_drop]
    omega
  obtain ⟨matchedLE, matchedBE⟩ := readSigned ((bytes.drop offset).take size)
    ((bytes.drop offset).drop size) size fieldWidth positive
  let field := (bytes.drop offset).take size
  let tail := (bytes.drop offset).drop size
  change field.length = size at fieldWidth
  have joined : field ++ tail = bytes.drop offset := List.take_append_drop _ _
  rw [← joined] at skipped
  change Erlang.erlang.«binary_part/3» _ _ _ = .ok (wireBytes field) at sliced
  change matchInteger (wireBytes (field ++ tail)) _ _ _ _ =
    some (.integer (signedInteger (littleOctets field) (2 ^ (size * 8 - 1))), wireBytes tail) at matchedLE
  change matchInteger (wireBytes (field ++ tail)) _ _ _ _ =
    some (.integer (signedInteger (bigOctets field) (2 ^ (size * 8 - 1))), wireBytes tail) at matchedBE
  have tailOK : matchTail (wireBytes tail) (.atom "all") 8 = true := matchTail_wireBytes tail
  have littleRef := referenceLittle field
  have bigRef := referenceBigZero field
  let boundary : Nat := 2 ^ (size * 8 - 1)
  have lowNull := signedNull (littleOctets field) boundary
  have highNull := signedNull (bigOctets field) boundary
  have lowRef := signedReferenceValue (littleOctets field) boundary
  have highRef := signedReferenceValue (bigOctets field) boundary
  unfold «signed_integer_getters_agree_with_twos_complement:ensures/3» «signed_readers/3»
  unfold integerByteWidth at width
  rcases width with rfl | rfl | rfl | rfl
  all_goals simp [wireBytes] at skipped matchedLE matchedBE tailOK sliced littleRef bigRef
  all_goals simp [boundary] at lowNull highNull lowRef highRef
  all_goals simp only [«decode_signed_little/3», «decode_signed_big/3»]
  · have same := sameOctetEndianness field fieldWidth
    simp [«signed/3», «signed_reference/3», «half/1», I8.«get_value/3», wireBytes, skipped,
      matchedBE, tailOK, extract_some, sliced, littleRef, bigRef, same, lowRef, lowNull]
    by_cases low : littleOctets field = 128 <;> simp [low, signedResult] <;>
      (split <;> simp_all) <;> (split <;> simp_all)
  · simp [«signed/3», «signed_reference/3», «half/1», I16.«get_value/3», wireBytes, skipped,
      matchedLE, matchedBE, tailOK, extract_some, sliced, littleRef, bigRef,
      lowRef, highRef, lowNull, highNull]
    by_cases low : littleOctets field = 32768 <;>
      by_cases high : bigOctets field = 32768 <;> simp [low, high, signedResult] <;>
        (split <;> simp_all) <;> (split <;> simp_all)
  · simp [«signed/3», «signed_reference/3», «half/1», I32.«get_value/3», wireBytes, skipped,
      matchedLE, matchedBE, tailOK, extract_some, sliced, littleRef, bigRef,
      lowRef, highRef, lowNull, highNull]
    by_cases low : littleOctets field = 2147483648 <;>
      by_cases high : bigOctets field = 2147483648 <;> simp [low, high, signedResult] <;>
        (split <;> simp_all) <;> (split <;> simp_all)
  · simp [«signed/3», «signed_reference/3», «half/1», I64.«get_value/3», wireBytes, skipped,
      matchedLE, matchedBE, tailOK, extract_some, sliced, littleRef, bigRef,
      lowRef, highRef, lowNull, highNull]
    by_cases low : littleOctets field = 9223372036854775808 <;>
      by_cases high : bigOctets field = 9223372036854775808 <;> simp [low, high, signedResult] <;>
        (split <;> simp_all) <;> (split <;> simp_all)

end GridCodecProofs
