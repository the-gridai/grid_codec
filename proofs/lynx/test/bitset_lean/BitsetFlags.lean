module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.BitsetTest
public import Erlang.program

@[expose] public section

set_option maxRecDepth 8192
set_option maxHeartbeats 3000000

namespace GridCodecProofs.BitsetFlags

open Lynx Lynx.Term.Bitstring
open Elixir.GridCodec.Lynx
open Elixir.GridCodec.Lynx.BitsetTest

theorem land_two_pow (m i : Nat) :
    m &&& 2 ^ i = if m / 2 ^ i % 2 = 1 then 2 ^ i else 0 := by
  apply Nat.eq_of_testBit_eq
  intro j
  rw [Nat.testBit_and]
  by_cases h : m / 2 ^ i % 2 = 1
  · simp only [h, ↓reduceIte, Nat.testBit_two_pow]
    by_cases e : i = j
    · subst e; simp [Nat.testBit_eq_decide_div_mod_eq, h]
    · simp [e]
  · simp only [h, ↓reduceIte, Nat.zero_testBit, Nat.testBit_two_pow]
    by_cases e : i = j
    · subst e; simp [Nat.testBit_eq_decide_div_mod_eq, h]
    · simp [e]

/-- `band` with a single-bit mask keeps that bit of a nonnegative integer. -/
theorem band_bit (n : Int) (i : Nat) (nonnegative : 0 ≤ n) :
    Erlang.erlang.«band/2» (.integer n) (.integer (2 ^ i)) =
      .ok (.integer (if n / 2 ^ i % 2 = 1 then 2 ^ i else 0)) := by
  obtain ⟨m, rfl⟩ := Int.eq_ofNat_of_zero_le nonnegative
  have mask : (2 : Int) ^ i = Int.ofNat (2 ^ i) := by simp [Int.natCast_pow]
  have bit : (m : Int) / 2 ^ i % 2 = ((m / 2 ^ i % 2 : Nat) : Int) := by
    simp [Int.natCast_emod, Int.natCast_ediv, Int.natCast_pow]
  rw [mask]
  simp only [Erlang.erlang.«band/2», land_two_pow]
  rw [← mask, bit]
  by_cases h : m / 2 ^ i % 2 = 1
  · simp [h]
  · have h' : ¬ ((m / 2 ^ i % 2 : Nat) : Int) = 1 := by omega
    simp only [h, h', ↓reduceIte]
    rfl

def dispatch (extra : Nat) := Lynx.Dispatcher.ofTable Erlang.program.fun_table (extra + 4)

private theorem ediv_nonneg' (n w : Int) (h : 0 ≤ n) (p : 0 ≤ w) : 0 ≤ n / w := Int.ediv_nonneg h p

theorem fromInteger8 (d : Lynx.Dispatcher) (n : Int) (h : 0 ≤ n) :
    Elixir.GridCodec.Lynx.Types.Bits8.«from_integer/1» d (.integer n) =
      «expected_flags/2» d (.integer n) (.integer 128) := by
  have b0 : Erlang.erlang.«band/2» (.integer n) (.integer 1) =
      .ok (.integer (if n / 1 % 2 = 1 then 1 else 0)) := band_bit n 0 h
  have bt : Erlang.erlang.«band/2» (.integer n) (.integer 128) =
      .ok (.integer (if n / 128 % 2 = 1 then 128 else 0)) := band_bit n 7 h
  simp [Elixir.GridCodec.Lynx.Types.Bits8.«from_integer/1», «expected_flags/2», «bit_set?/2»,
    b0, bt, h, Int.tmod_eq_emod_of_nonneg (ediv_nonneg' n 128 h (by decide))]
  by_cases r : n % 2 = 1 <;> by_cases w : n / 128 % 2 = 1 <;> simp [r, w]

theorem expectedOk8 (extra : Nat) (n : Int) (h : 0 ≤ n) :
    ∃ t, «expected_flags/2» (dispatch extra) (.integer n) (.integer 128) = .ok t := by
  simp [«expected_flags/2», «bit_set?/2», h,
    Int.tmod_eq_emod_of_nonneg (ediv_nonneg' n 128 h (by decide))]
  by_cases r : n % 2 = 1 <;> by_cases w : n / 128 % 2 = 1 <;> simp [r, w] <;> (cbv; exact ⟨_, rfl⟩)

theorem fromInteger16 (d : Lynx.Dispatcher) (n : Int) (h : 0 ≤ n) :
    Elixir.GridCodec.Lynx.Types.Bits16.«from_integer/1» d (.integer n) =
      «expected_flags/2» d (.integer n) (.integer 32768) := by
  have b0 : Erlang.erlang.«band/2» (.integer n) (.integer 1) =
      .ok (.integer (if n / 1 % 2 = 1 then 1 else 0)) := band_bit n 0 h
  have bt : Erlang.erlang.«band/2» (.integer n) (.integer 32768) =
      .ok (.integer (if n / 32768 % 2 = 1 then 32768 else 0)) := band_bit n 15 h
  simp [Elixir.GridCodec.Lynx.Types.Bits16.«from_integer/1», «expected_flags/2», «bit_set?/2»,
    b0, bt, h, Int.tmod_eq_emod_of_nonneg (ediv_nonneg' n 32768 h (by decide))]
  by_cases r : n % 2 = 1 <;> by_cases w : n / 32768 % 2 = 1 <;> simp [r, w]

theorem expectedOk16 (extra : Nat) (n : Int) (h : 0 ≤ n) :
    ∃ t, «expected_flags/2» (dispatch extra) (.integer n) (.integer 32768) = .ok t := by
  simp [«expected_flags/2», «bit_set?/2», h,
    Int.tmod_eq_emod_of_nonneg (ediv_nonneg' n 32768 h (by decide))]
  by_cases r : n % 2 = 1 <;> by_cases w : n / 32768 % 2 = 1 <;> simp [r, w] <;> (cbv; exact ⟨_, rfl⟩)

theorem fromInteger32 (d : Lynx.Dispatcher) (n : Int) (h : 0 ≤ n) :
    Elixir.GridCodec.Lynx.Types.Bits32.«from_integer/1» d (.integer n) =
      «expected_flags/2» d (.integer n) (.integer 2147483648) := by
  have b0 : Erlang.erlang.«band/2» (.integer n) (.integer 1) =
      .ok (.integer (if n / 1 % 2 = 1 then 1 else 0)) := band_bit n 0 h
  have bt : Erlang.erlang.«band/2» (.integer n) (.integer 2147483648) =
      .ok (.integer (if n / 2147483648 % 2 = 1 then 2147483648 else 0)) := band_bit n 31 h
  simp [Elixir.GridCodec.Lynx.Types.Bits32.«from_integer/1», «expected_flags/2», «bit_set?/2»,
    b0, bt, h, Int.tmod_eq_emod_of_nonneg (ediv_nonneg' n 2147483648 h (by decide))]
  by_cases r : n % 2 = 1 <;> by_cases w : n / 2147483648 % 2 = 1 <;> simp [r, w]

theorem expectedOk32 (extra : Nat) (n : Int) (h : 0 ≤ n) :
    ∃ t, «expected_flags/2» (dispatch extra) (.integer n) (.integer 2147483648) = .ok t := by
  simp [«expected_flags/2», «bit_set?/2», h,
    Int.tmod_eq_emod_of_nonneg (ediv_nonneg' n 2147483648 h (by decide))]
  by_cases r : n % 2 = 1 <;> by_cases w : n / 2147483648 % 2 = 1 <;> simp [r, w] <;> (cbv; exact ⟨_, rfl⟩)

theorem fromInteger64 (d : Lynx.Dispatcher) (n : Int) (h : 0 ≤ n) :
    Elixir.GridCodec.Lynx.Types.Bits64.«from_integer/1» d (.integer n) =
      «expected_flags/2» d (.integer n) (.integer 9223372036854775808) := by
  have b0 : Erlang.erlang.«band/2» (.integer n) (.integer 1) =
      .ok (.integer (if n / 1 % 2 = 1 then 1 else 0)) := band_bit n 0 h
  have bt : Erlang.erlang.«band/2» (.integer n) (.integer 9223372036854775808) =
      .ok (.integer (if n / 9223372036854775808 % 2 = 1 then 9223372036854775808 else 0)) := band_bit n 63 h
  simp [Elixir.GridCodec.Lynx.Types.Bits64.«from_integer/1», «expected_flags/2», «bit_set?/2»,
    b0, bt, h, Int.tmod_eq_emod_of_nonneg (ediv_nonneg' n 9223372036854775808 h (by decide))]
  by_cases r : n % 2 = 1 <;> by_cases w : n / 9223372036854775808 % 2 = 1 <;> simp [r, w]

theorem expectedOk64 (extra : Nat) (n : Int) (h : 0 ≤ n) :
    ∃ t, «expected_flags/2» (dispatch extra) (.integer n) (.integer 9223372036854775808) = .ok t := by
  simp [«expected_flags/2», «bit_set?/2», h,
    Int.tmod_eq_emod_of_nonneg (ediv_nonneg' n 9223372036854775808 h (by decide))]
  by_cases r : n % 2 = 1 <;> by_cases w : n / 9223372036854775808 % 2 = 1 <;> simp [r, w] <;> (cbv; exact ⟨_, rfl⟩)

theorem from_integer_law (value : Term)
    (input : «bitset_from_integer_keeps_exactly_the_declared_set_bits:requires/1» value = .ok Term.true) :
    ∃ bound, ∀ depth, bound ≤ depth →
      Lynx.apply «bitset_from_integer_keeps_exactly_the_declared_set_bits:ensures/1»
        Erlang.program.fun_table depth value = .ok Term.true := by
  apply at_depth 4
  intro extra
  simp only [Lynx.apply_eq]
  cases value <;> simp [«bitset_from_integer_keeps_exactly_the_declared_set_bits:requires/1»,
    Erlang.erlang.«is_integer/1», Term.true, Term.false] at input
  rename_i n
  obtain ⟨t8, h8⟩ := expectedOk8 extra n input
  obtain ⟨t16, h16⟩ := expectedOk16 extra n input
  obtain ⟨t32, h32⟩ := expectedOk32 extra n input
  obtain ⟨t64, h64⟩ := expectedOk64 extra n input
  change «bitset_from_integer_keeps_exactly_the_declared_set_bits:ensures/1» (dispatch extra) _ = _
  simp [«bitset_from_integer_keeps_exactly_the_declared_set_bits:ensures/1», «from_integers/1»,
    «expected_from_integers/1», fromInteger8, fromInteger16, fromInteger32, fromInteger64,
    input, h8, h16, h32, h64]

private theorem octetEndianness {bits : List Bool} (width : bits.length = 8) :
    decodeInteger bits true = decodeInteger bits false := by
  obtain ⟨a, b, c, d, e, f, g, h, rfl⟩ := eight_bits width
  have addWeight (bit : Bool) (value weight : Nat) :
      (if bit then value + weight else value) = value + weight * bit.toNat := by
    cases bit <;> simp
  have bitValue (bit : Bool) : (if bit then 1 else 0) = bit.toNat := by cases bit <;> rfl
  simp [decodeInteger, List.zipIdx, addWeight, bitValue]
  omega

private def widthSupported (width : Nat) : Prop :=
  width = 1 ∨ width = 2 ∨ width = 4 ∨ width = 8

private theorem fieldDomain (wire offset size : Term)
    (valid : «complete_field?/3» wire offset size = .ok Term.true) :
    ∃ (bytes : List UInt8) (index width : Nat),
      wire = wireBytes bytes ∧ offset = .integer index ∧ size = .integer width ∧
      widthSupported width ∧ index + width ≤ bytes.length := by
  cases wire <;> simp [«complete_field?/3», Erlang.erlang.«is_binary/1»] at valid
  rename_i storage last validStorage
  have aligned : last = 0 := by
    by_cases aligned : last = 0
    · exact aligned
    · simp [aligned] at valid
  subst last
  cases offset <;> simp [Erlang.erlang.«is_integer/1»] at valid
  rename_i index
  cases size <;> simp at valid
  rename_i size
  rcases storage with ⟨⟨bytes⟩⟩
  have supported : size = 1 ∨ size = 2 ∨ size = 4 ∨ size = 8 := by
    by_cases one : size = 1
    · exact Or.inl one
    by_cases two : size = 2
    · exact Or.inr (Or.inl two)
    by_cases four : size = 4
    · exact Or.inr (Or.inr (Or.inl four))
    by_cases eight : size = 8
    · exact Or.inr (Or.inr (Or.inr eight))
    · simp [«supported_width?/1», one, two, four, eight] at valid
  have bounds : 0 ≤ index ∧ index + size ≤ (bytes.length : Int) := by
    rcases supported with rfl | rfl | rfl | rfl <;> by_cases positive : 0 ≤ index <;>
      simp [«supported_width?/1», positive, Erlang.erlang.«byte_size/1», ByteArray.size] at valid ⊢ <;>
      exact valid
  have nonnegative : 0 ≤ size := by rcases supported with rfl | rfl | rfl | rfl <;> decide
  obtain ⟨index, rfl⟩ := Int.eq_ofNat_of_zero_le bounds.1
  obtain ⟨width, rfl⟩ := Int.eq_ofNat_of_zero_le nonnegative
  refine ⟨bytes, index, width, rfl, rfl, rfl, ?_, by omega⟩
  rcases supported with one | two | four | eight
  · exact Or.inl (by omega)
  · exact Or.inr (Or.inl (by omega))
  · exact Or.inr (Or.inr (Or.inl (by omega)))
  · exact Or.inr (Or.inr (Or.inr (by omega)))

private def fieldBits (bytes : List UInt8) : List Bool := toBits ⟨bytes.toArray⟩ 0

private theorem fieldBitsLength (bytes : List UInt8) : (fieldBits bytes).length = bytes.length * 8 := by
  simpa [fieldBits, ByteArray.size] using aligned_bit_length ⟨bytes.toArray⟩

private theorem rawField (field tail : List UInt8) (little : Bool) (width : Nat)
    (exactWidth : field.length = width) :
    matchInteger (wireBytes (field ++ tail)) (.integer (width * 8 : Nat)) 1 false little =
      some (.integer (decodeInteger (fieldBits field) little), wireBytes tail) := by
  have complete : wireBytes (field ++ tail) = ofBits (fieldBits field ++ fieldBits tail) :=
    (ofBits_append_wireBytes field tail).symm
  have length : (fieldBits field).length = width * 8 := by rw [fieldBitsLength, exactWidth]
  rw [complete]
  simp only [matchInteger, ofBits, pack_toBits]
  simp [← length, fieldBits]
  exact (ofBits_wireBytes tail)

theorem getters_law (wire offset width : Term)
    (input : «bitset_getters_read_every_word_in_both_byte_orders:requires/3» wire offset width = .ok Term.true) :
    ∃ bound, ∀ depth, bound ≤ depth →
      Lynx.apply «bitset_getters_read_every_word_in_both_byte_orders:ensures/3»
        Erlang.program.fun_table depth wire offset width = .ok Term.true := by
  apply at_depth 4
  intro extra
  simp only [Lynx.apply_eq]
  change «bitset_getters_read_every_word_in_both_byte_orders:ensures/3» (dispatch extra) _ _ _ = _
  have valid : «complete_field?/3» wire offset width = .ok Term.true := input
  obtain ⟨bytes, index, width, rfl, rfl, rfl, widths, fits⟩ := fieldDomain _ _ _ valid
  have ⟨skipped, _, _⟩ := wire_slice bytes, index, width
  simp only [Int.toNat_natCast] at skipped
  let field := (bytes.drop index).take width
  let tail := (bytes.drop index).drop width
  have joined : field ++ tail = bytes.drop index := List.take_append_drop _ _
  rw [← joined] at skipped
  have length : field.length = width := by simp only [field, List.length_take, List.length_drop]; omega
  have readLE := rawField field tail true width length
  have readBE := rawField field tail false width length
  have tailOK := matchTail_wireBytes tail
  have lowNonneg : (0 : Int) ≤ (decodeInteger (fieldBits field) true : Nat) := Int.natCast_nonneg _
  have highNonneg : (0 : Int) ≤ (decodeInteger (fieldBits field) false : Nat) := Int.natCast_nonneg _
  have byteOrdersAgree (one : width = 1) :
      decodeInteger (fieldBits field) true = decodeInteger (fieldBits field) false := by
    have byteWidth : (fieldBits field).length = 8 := by rw [fieldBitsLength, length, one]
    exact octetEndianness byteWidth
  generalize decodeInteger (fieldBits field) true = low at readLE lowNonneg byteOrdersAgree
  generalize decodeInteger (fieldBits field) false = high at readBE highNonneg byteOrdersAgree
  rcases widths with rfl | rfl | rfl | rfl
  all_goals simp [wireBytes] at skipped readLE readBE tailOK
  · obtain rfl := byteOrdersAgree rfl
    obtain ⟨tL, hL⟩ := expectedOk8 extra low lowNonneg
    simp [«bitset_getters_read_every_word_in_both_byte_orders:ensures/3», «getters/3»,
      «expected_getters/3», «top_weight/1», wireBytes, skipped, readLE, readBE, tailOK,
      extract_some, fromInteger8, hL]
  · obtain ⟨tL, hL⟩ := expectedOk16 extra low lowNonneg
    obtain ⟨tH, hH⟩ := expectedOk16 extra high highNonneg
    simp [«bitset_getters_read_every_word_in_both_byte_orders:ensures/3», «getters/3»,
      «expected_getters/3», «top_weight/1», wireBytes, skipped, readLE, readBE, tailOK,
      extract_some, fromInteger16, hL, hH]
  · obtain ⟨tL, hL⟩ := expectedOk32 extra low lowNonneg
    obtain ⟨tH, hH⟩ := expectedOk32 extra high highNonneg
    simp [«bitset_getters_read_every_word_in_both_byte_orders:ensures/3», «getters/3»,
      «expected_getters/3», «top_weight/1», wireBytes, skipped, readLE, readBE, tailOK,
      extract_some, fromInteger32, hL, hH]
  · obtain ⟨tL, hL⟩ := expectedOk64 extra low lowNonneg
    obtain ⟨tH, hH⟩ := expectedOk64 extra high highNonneg
    simp [«bitset_getters_read_every_word_in_both_byte_orders:ensures/3», «getters/3»,
      «expected_getters/3», «top_weight/1», wireBytes, skipped, readLE, readBE, tailOK,
      extract_some, fromInteger64, hL, hH]

theorem decoders_law (wire width : Term)
    (input : «bitset_decoders_preserve_every_remainder:requires/2» wire width = .ok Term.true) :
    ∃ bound, ∀ depth, bound ≤ depth →
      Lynx.apply «bitset_decoders_preserve_every_remainder:ensures/2»
        Erlang.program.fun_table depth wire width = .ok Term.true := by
  apply at_depth 4
  intro extra
  simp only [Lynx.apply_eq]
  change «bitset_decoders_preserve_every_remainder:ensures/2» (dispatch extra) _ _ = _
  have valid : «complete_field?/3» wire (.integer 0) width = .ok Term.true := input
  obtain ⟨bytes, index, width, rfl, indexEq, rfl, widths, fits⟩ := fieldDomain wire (.integer 0) width valid
  have fits : width ≤ bytes.length := by simp at indexEq; omega
  let field := bytes.take width
  let tail := bytes.drop width
  have joined : field ++ tail = bytes := List.take_append_drop _ _
  have length : field.length = width := by simp [field, List.length_take, Nat.min_eq_left fits]
  have readLE := rawField field tail true width length
  have readBE := rawField field tail false width length
  rw [joined] at readLE readBE
  have tailOK := matchTail_wireBytes tail
  have lowNonneg : (0 : Int) ≤ (decodeInteger (fieldBits field) true : Nat) := Int.natCast_nonneg _
  have highNonneg : (0 : Int) ≤ (decodeInteger (fieldBits field) false : Nat) := Int.natCast_nonneg _
  have byteOrdersAgree (one : width = 1) :
      decodeInteger (fieldBits field) true = decodeInteger (fieldBits field) false := by
    have byteWidth : (fieldBits field).length = 8 := by rw [fieldBitsLength, length, one]
    exact octetEndianness byteWidth
  generalize decodeInteger (fieldBits field) true = low at readLE lowNonneg byteOrdersAgree
  generalize decodeInteger (fieldBits field) false = high at readBE highNonneg byteOrdersAgree
  rcases widths with rfl | rfl | rfl | rfl
  all_goals simp [wireBytes] at readLE readBE tailOK
  · obtain rfl := byteOrdersAgree rfl
    obtain ⟨tL, hL⟩ := expectedOk8 extra low lowNonneg
    simp [«bitset_decoders_preserve_every_remainder:ensures/2», «observed_decoders/2», «decode_field/3», «expected_decoders/2», «top_weight/1», wireBytes, readLE, readBE, tailOK,
      extract_some, fromInteger8, hL]
  · obtain ⟨tL, hL⟩ := expectedOk16 extra low lowNonneg
    obtain ⟨tH, hH⟩ := expectedOk16 extra high highNonneg
    simp [«bitset_decoders_preserve_every_remainder:ensures/2», «observed_decoders/2», «decode_field/3», «expected_decoders/2», «top_weight/1», wireBytes, readLE, readBE, tailOK,
      extract_some, fromInteger16, hL, hH]
  · obtain ⟨tL, hL⟩ := expectedOk32 extra low lowNonneg
    obtain ⟨tH, hH⟩ := expectedOk32 extra high highNonneg
    simp [«bitset_decoders_preserve_every_remainder:ensures/2», «observed_decoders/2», «decode_field/3», «expected_decoders/2», «top_weight/1», wireBytes, readLE, readBE, tailOK,
      extract_some, fromInteger32, hL, hH]
  · obtain ⟨tL, hL⟩ := expectedOk64 extra low lowNonneg
    obtain ⟨tH, hH⟩ := expectedOk64 extra high highNonneg
    simp [«bitset_decoders_preserve_every_remainder:ensures/2», «observed_decoders/2», «decode_field/3», «expected_decoders/2», «top_weight/1», wireBytes, readLE, readBE, tailOK,
      extract_some, fromInteger64, hL, hH]

private theorem wordDomain (wire size : Term)
    (valid : «bitset_standalone_decode_reads_every_little_endian_word:requires/2» wire size = .ok Term.true) :
    ∃ (bytes : List UInt8) (width : Nat),
      wire = wireBytes bytes ∧ size = .integer width ∧ widthSupported width ∧ bytes.length = width := by
  simp only [«bitset_standalone_decode_reads_every_little_endian_word:requires/2»] at valid
  cases wire <;> simp [«exact_word?/2», Erlang.erlang.«is_binary/1»] at valid
  rename_i storage last validStorage
  have aligned : last = 0 := by
    by_cases aligned : last = 0
    · exact aligned
    · simp [aligned] at valid
  subst last
  cases size <;> simp [Erlang.erlang.«is_integer/1»] at valid
  rename_i size
  rcases storage with ⟨⟨bytes⟩⟩
  have supported : size = 1 ∨ size = 2 ∨ size = 4 ∨ size = 8 := by
    by_cases one : size = 1
    · exact Or.inl one
    by_cases two : size = 2
    · exact Or.inr (Or.inl two)
    by_cases four : size = 4
    · exact Or.inr (Or.inr (Or.inl four))
    by_cases eight : size = 8
    · exact Or.inr (Or.inr (Or.inr eight))
    · simp [«supported_width?/1», one, two, four, eight] at valid
  have sized : (bytes.length : Int) = size := by
    rcases supported with rfl | rfl | rfl | rfl <;>
      simp [«supported_width?/1», Erlang.erlang.«byte_size/1», ByteArray.size] at valid ⊢ <;>
      exact valid
  have nonnegative : 0 ≤ size := by rcases supported with rfl | rfl | rfl | rfl <;> decide
  obtain ⟨width, rfl⟩ := Int.eq_ofNat_of_zero_le nonnegative
  refine ⟨bytes, width, rfl, rfl, ?_, by omega⟩
  rcases supported with one | two | four | eight
  · exact Or.inl (by omega)
  · exact Or.inr (Or.inl (by omega))
  · exact Or.inr (Or.inr (Or.inl (by omega)))
  · exact Or.inr (Or.inr (Or.inr (by omega)))

theorem word_law (wire width : Term)
    (input : «bitset_standalone_decode_reads_every_little_endian_word:requires/2» wire width = .ok Term.true) :
    ∃ bound, ∀ depth, bound ≤ depth →
      Lynx.apply «bitset_standalone_decode_reads_every_little_endian_word:ensures/2»
        Erlang.program.fun_table depth wire width = .ok Term.true := by
  apply at_depth 4
  intro extra
  simp only [Lynx.apply_eq]
  change «bitset_standalone_decode_reads_every_little_endian_word:ensures/2» (dispatch extra) _ _ = _
  obtain ⟨bytes, width, rfl, rfl, widths, exact⟩ := wordDomain wire width input
  have fits : width ≤ bytes.length := by omega
  let field := bytes.take width
  let tail := bytes.drop width
  have joined : field ++ tail = bytes := List.take_append_drop _ _
  have empty : tail = [] := by simp [tail, exact]
  have emptyBits : bitSize ⟨#[]⟩ 0 = 0 := rfl
  have length : field.length = width := by simp [field, List.length_take, Nat.min_eq_left fits]
  have readLE := rawField field tail true width length
  have readBE := rawField field tail false width length
  rw [joined] at readLE readBE
  have tailOK := matchTail_wireBytes tail
  have lowNonneg : (0 : Int) ≤ (decodeInteger (fieldBits field) true : Nat) := Int.natCast_nonneg _
  have highNonneg : (0 : Int) ≤ (decodeInteger (fieldBits field) false : Nat) := Int.natCast_nonneg _
  have byteOrdersAgree (one : width = 1) :
      decodeInteger (fieldBits field) true = decodeInteger (fieldBits field) false := by
    have byteWidth : (fieldBits field).length = 8 := by rw [fieldBitsLength, length, one]
    exact octetEndianness byteWidth
  generalize decodeInteger (fieldBits field) true = low at readLE lowNonneg byteOrdersAgree
  generalize decodeInteger (fieldBits field) false = high at readBE highNonneg byteOrdersAgree
  rcases widths with rfl | rfl | rfl | rfl
  all_goals simp [wireBytes] at readLE readBE tailOK
  · obtain rfl := byteOrdersAgree rfl
    obtain ⟨tL, hL⟩ := expectedOk8 extra low lowNonneg
    simp [«bitset_standalone_decode_reads_every_little_endian_word:ensures/2», «decode_word/2», «expected_word/2», empty, matchEnd, emptyBits, «top_weight/1», wireBytes, readLE, readBE,
      extract_some, fromInteger8, Elixir.GridCodec.Lynx.Types.Bits8.«decode/1», hL]
  · obtain ⟨tL, hL⟩ := expectedOk16 extra low lowNonneg
    simp [«bitset_standalone_decode_reads_every_little_endian_word:ensures/2», «decode_word/2», «expected_word/2», empty, matchEnd, emptyBits, «top_weight/1», wireBytes, readLE,
      extract_some, fromInteger16, Elixir.GridCodec.Lynx.Types.Bits16.«decode/1», hL]
  · obtain ⟨tL, hL⟩ := expectedOk32 extra low lowNonneg
    simp [«bitset_standalone_decode_reads_every_little_endian_word:ensures/2», «decode_word/2», «expected_word/2», empty, matchEnd, emptyBits, «top_weight/1», wireBytes, readLE,
      extract_some, fromInteger32, Elixir.GridCodec.Lynx.Types.Bits32.«decode/1», hL]
  · obtain ⟨tL, hL⟩ := expectedOk64 extra low lowNonneg
    simp [«bitset_standalone_decode_reads_every_little_endian_word:ensures/2», «decode_word/2», «expected_word/2», empty, matchEnd, emptyBits, «top_weight/1», wireBytes, readLE,
      extract_some, fromInteger64, Elixir.GridCodec.Lynx.Types.Bits64.«decode/1», hL]

end GridCodecProofs.BitsetFlags
