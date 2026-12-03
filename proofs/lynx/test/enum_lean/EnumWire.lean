module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.EnumWireTest
public import Elixir.GridCodec.Lynx.Types.Side
public import Elixir.GridCodec.Lynx.Types.Side16
public import Elixir.GridCodec.Lynx.Types.Side32

@[expose] public section

namespace GridCodecProofs.EnumWire

open Lynx Lynx.Term.Bitstring
open Elixir.GridCodec.Lynx.EnumWireTest

private theorem octetEndianness {bits : List Bool} (width : bits.length = 8) :
    decodeInteger bits true = decodeInteger bits false := by
  obtain ⟨a, b, c, d, e, f, g, h, rfl⟩ := eight_bits width
  have addWeight (bit : Bool) (value weight : Nat) :
      (if bit then value + weight else value) = value + weight * bit.toNat := by
    cases bit <;> simp
  have bitValue (bit : Bool) : (if bit then 1 else 0) = bit.toNat := by cases bit <;> rfl
  simp [decodeInteger, List.zipIdx, addWeight, bitValue]
  omega

private theorem matchOctetLittle (byte : UInt8) (tail : List UInt8) :
    matchInteger (wireBytes (byte :: tail)) (.integer 8) 1 false true =
      some (.integer byte.toNat, wireBytes tail) := by
  let bits := toBits ⟨(byte :: tail).toArray⟩ 0
  have fits : 8 ≤ bits.length := by
    simp [bits, aligned_bit_length, ByteArray.size]
    omega
  have same := octetEndianness (show (bits.take 8).length = 8 by simp [List.length_take, fits])
  dsimp only [bits] at same
  calc
    _ = matchInteger (wireBytes (byte :: tail)) (.integer 8) 1 false false := by
      simp [matchInteger, wireBytes, same]
    _ = _ := matchInteger_byte byte tail _

private theorem sideOctets (byte : UInt8) (tail : List UInt8) :
    «enum_side_reader_preserves_every_wire_suffix:ensures/1» (wireBytes (byte :: tail)) = .ok Term.true := by
  have big : matchInteger (wireBytes (byte :: tail)) (.integer 8) 1 false false =
      some (.integer byte.toNat, wireBytes tail) := matchInteger_byte byte tail _
  have little := matchOctetLittle byte tail
  have tailOK := matchTail_wireBytes tail
  by_cases isNull : (byte.toNat : Int) = 255 <;>
  by_cases isBid : (byte.toNat : Int) = 1 <;>
  by_cases isAsk : (byte.toNat : Int) = 2 <;>
    simp_all [«enum_side_reader_preserves_every_wire_suffix:ensures/1», «reference/1»,
      Elixir.GridCodec.Lynx.Types.Side.«decode/1», Elixir.GridCodec.Lynx.Types.Side.«to_atom/1»,
      extract_some]

theorem sideWire (wire : Term) (valid : «enum_side_reader_preserves_every_wire_suffix:requires/1» wire = .ok Term.true) :
    «enum_side_reader_preserves_every_wire_suffix:ensures/1» wire = .ok Term.true := by
  cases wire <;>
    simp [«enum_side_reader_preserves_every_wire_suffix:requires/1», «complete?/1»,
      Erlang.erlang.«is_binary/1»] at valid
  rename_i storage last validStorage
  have aligned : last = 0 := by
    by_cases aligned : last = 0
    · exact aligned
    · simp [aligned] at valid
  subst last
  rcases storage with ⟨⟨bytes⟩⟩
  cases bytes with
  | nil => simp [Erlang.erlang.«byte_size/1», ByteArray.size, Term.false] at valid
  | cons byte tail => exact sideOctets byte tail

private def widthSupported (width : Nat) : Prop := width = 1 ∨ width = 2 ∨ width = 4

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
  have supported : size = 1 ∨ size = 2 ∨ size = 4 := by
    by_cases one : size = 1
    · exact Or.inl one
    by_cases two : size = 2
    · exact Or.inr (Or.inl two)
    by_cases four : size = 4
    · exact Or.inr (Or.inr four)
    · simp [«supported_width?/1», one, two, four] at valid
  have bounds : 0 ≤ index ∧ index + size ≤ (bytes.length : Int) := by
    rcases supported with rfl | rfl | rfl <;> by_cases positive : 0 ≤ index <;>
      simp [«supported_width?/1», positive, Erlang.erlang.«byte_size/1», ByteArray.size] at valid ⊢ <;>
      exact valid
  have nonnegative : 0 ≤ size := by rcases supported with rfl | rfl | rfl <;> decide
  obtain ⟨index, rfl⟩ := Int.eq_ofNat_of_zero_le bounds.1
  obtain ⟨width, rfl⟩ := Int.eq_ofNat_of_zero_le nonnegative
  refine ⟨bytes, index, width, rfl, rfl, rfl, ?_, by omega⟩
  rcases supported with one | two | four
  · exact Or.inl (by omega)
  · exact Or.inr (Or.inl (by omega))
  · exact Or.inr (Or.inr (by omega))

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

local macro "compareEnumLabels " low:ident high:ident sentinel:num converter:ident : tactic =>
  `(tactic|
    (unfold $converter «expected_label/2»
     by_cases lowNull : $low = $sentinel <;>
     by_cases lowBid : $low = 1 <;>
     by_cases lowAsk : $low = 2 <;>
     by_cases highNull : $high = $sentinel <;>
     by_cases highBid : $high = 1 <;>
     by_cases highAsk : $high = 2 <;>
     simp_all))

theorem allGetters (wire offset size : Term)
    (valid : «enum_getters_read_both_byte_orders_at_every_valid_offset:requires/3» wire offset size = .ok Term.true) :
    «enum_getters_read_both_byte_orders_at_every_valid_offset:ensures/3» wire offset size = .ok Term.true := by
  obtain ⟨bytes, index, width, rfl, rfl, rfl, widths, fits⟩ := fieldDomain _ _ _ valid
  have ⟨skipped, _, _⟩ := wire_slice bytes, index, width
  simp only [Int.toNat_natCast] at skipped
  let field := (bytes.drop index).take width
  let tail := (bytes.drop index).drop width
  have joined : field ++ tail = bytes.drop index := List.take_append_drop _ _
  rw [← joined] at skipped
  have length : field.length = width := by simp only [field, List.length_take, List.length_drop]; omega
  let rawLE : Int := decodeInteger (fieldBits field) true
  let rawBE : Int := decodeInteger (fieldBits field) false
  have readLE : matchInteger (wireBytes (field ++ tail)) (.integer (width * 8 : Nat)) 1 false true =
      some (.integer rawLE, wireBytes tail) := rawField field tail true width length
  have readBE : matchInteger (wireBytes (field ++ tail)) (.integer (width * 8 : Nat)) 1 false false =
      some (.integer rawBE, wireBytes tail) := rawField field tail false width length
  have tailOK := matchTail_wireBytes tail
  have byteOrdersAgree (one : width = 1) : rawLE = rawBE := by
    have byteWidth : (fieldBits field).length = 8 := by rw [fieldBitsLength, length, one]
    exact congrArg (fun n : Nat => (n : Int)) (octetEndianness byteWidth)
  rcases widths with rfl | rfl | rfl
  all_goals simp [wireBytes] at skipped readLE readBE tailOK
  · have same := byteOrdersAgree rfl
    simp [«enum_getters_read_both_byte_orders_at_every_valid_offset:ensures/3»,
      «getters/4», «expected_getters/3», wireBytes, skipped, readLE, readBE, tailOK,
      extract_some, same, Elixir.GridCodec.Lynx.Types.Side.«get_value/3»]
    generalize rawBE = raw
    compareEnumLabels raw raw 255 Elixir.GridCodec.Lynx.Types.Side.«to_atom/1»
  · simp [«enum_getters_read_both_byte_orders_at_every_valid_offset:ensures/3»,
      «getters/4», «expected_getters/3», wireBytes, skipped, readLE, readBE, tailOK,
      extract_some, Elixir.GridCodec.Lynx.Types.Side16.«get_value/3»]
    generalize rawLE = low
    generalize rawBE = high
    compareEnumLabels low high 65535 Elixir.GridCodec.Lynx.Types.Side16.«to_atom/1»
  · simp [«enum_getters_read_both_byte_orders_at_every_valid_offset:ensures/3»,
      «getters/4», «expected_getters/3», wireBytes, skipped, readLE, readBE, tailOK,
      extract_some, Elixir.GridCodec.Lynx.Types.Side32.«get_value/3»]
    generalize rawLE = low
    generalize rawBE = high
    compareEnumLabels low high 4294967295 Elixir.GridCodec.Lynx.Types.Side32.«to_atom/1»

theorem allDecoders (wire size : Term)
    (valid : «enum_decoders_preserve_remainders_at_all_supported_widths:requires/2» wire size = .ok Term.true) :
    «enum_decoders_preserve_remainders_at_all_supported_widths:ensures/2» wire size = .ok Term.true := by
  obtain ⟨bytes, index, width, rfl, indexEq, rfl, widths, fits⟩ := fieldDomain wire (.integer 0) size valid
  have fits : width ≤ bytes.length := by simp at indexEq; omega
  let field := bytes.take width
  let tail := bytes.drop width
  have joined : field ++ tail = bytes := List.take_append_drop _ _
  have length : field.length = width := by simp [field, List.length_take, Nat.min_eq_left fits]
  let rawLE : Int := decodeInteger (fieldBits field) true
  let rawBE : Int := decodeInteger (fieldBits field) false
  have readLE : matchInteger (wireBytes (field ++ tail)) (.integer (width * 8 : Nat)) 1 false true =
      some (.integer rawLE, wireBytes tail) := rawField field tail true width length
  have readBE : matchInteger (wireBytes (field ++ tail)) (.integer (width * 8 : Nat)) 1 false false =
      some (.integer rawBE, wireBytes tail) := rawField field tail false width length
  rw [joined] at readLE readBE
  have tailOK := matchTail_wireBytes tail
  have byteOrdersAgree (one : width = 1) : rawLE = rawBE := by
    have byteWidth : (fieldBits field).length = 8 := by rw [fieldBitsLength, length, one]
    exact congrArg (fun n : Nat => (n : Int)) (octetEndianness byteWidth)
  rcases widths with rfl | rfl | rfl
  all_goals simp [wireBytes] at readLE readBE tailOK
  · have same := byteOrdersAgree rfl
    simp [«enum_decoders_preserve_remainders_at_all_supported_widths:ensures/2»,
      «observed_decoders/2», «decode_prefix/2», «decode_field/3», «expected_decoders/2»,
      wireBytes, readLE, readBE, tailOK, extract_some, same,
      Elixir.GridCodec.Lynx.Types.Side.«decode/1»]
    generalize rawBE = raw
    compareEnumLabels raw raw 255 Elixir.GridCodec.Lynx.Types.Side.«to_atom/1»
  · simp [«enum_decoders_preserve_remainders_at_all_supported_widths:ensures/2»,
      «observed_decoders/2», «decode_prefix/2», «decode_field/3», «expected_decoders/2»,
      wireBytes, readLE, readBE, tailOK, extract_some,
      Elixir.GridCodec.Lynx.Types.Side16.«decode/1»]
    generalize rawLE = low
    generalize rawBE = high
    compareEnumLabels low high 65535 Elixir.GridCodec.Lynx.Types.Side16.«to_atom/1»
  · simp [«enum_decoders_preserve_remainders_at_all_supported_widths:ensures/2»,
      «observed_decoders/2», «decode_prefix/2», «decode_field/3», «expected_decoders/2»,
      wireBytes, readLE, readBE, tailOK, extract_some,
      Elixir.GridCodec.Lynx.Types.Side32.«decode/1»]
    generalize rawLE = low
    generalize rawBE = high
    compareEnumLabels low high 4294967295 Elixir.GridCodec.Lynx.Types.Side32.«to_atom/1»

end GridCodecProofs.EnumWire
