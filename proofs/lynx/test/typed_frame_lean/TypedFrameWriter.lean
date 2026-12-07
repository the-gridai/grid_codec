module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.TypedFramesTest

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.TypedFrameWriter

open Lynx Term.Bitstring
open Elixir.GridCodec.Lynx.TypedFramesTest

/-- Successively take the lowest octet and divide by the radix. -/
def littleOctets (value : Nat) : Nat → List UInt8
  | 0 => []
  | width + 1 => UInt8.ofNat value :: littleOctets (value / 256) width

private theorem byteBits (n : Nat) :
    integerBits (n : Int) 8 false = toBits ⟨#[UInt8.ofNat n]⟩ 0 := by
  have octet := integerSegment_byte (UInt8.ofNat n)
  have bits : integerSegment (.integer (UInt8.ofNat n).toNat) (.integer 8) 1 false =
      .ok (ofBits (integerBits (UInt8.ofNat n).toNat 8 false)) :=
    integerSegment_bits _ 8
  rw [bits] at octet
  have reduced := integerBits_decodeInteger (integerBits (n : Int) 8 false)
  rw [decodeInteger_integerBits, integerBits_length] at reduced
  change integerBits ((n % 256 : Nat) : Int) 8 false = _ at reduced
  have octetValue : (UInt8.ofNat n).toNat = n % 256 := by simp
  rw [octetValue, reduced] at octet
  have bytes := congrArg (fun t : Term =>
    match t with | .bitstring packed tail _ => toBits packed tail | _ => []) (Except.ok.inj octet)
  simpa only [ofBits, pack_toBits] using bytes

private theorem positionalBits (value width : Nat) :
    integerBits (value : Int) (width * 8) true =
      toBits ⟨(littleOctets value width).toArray⟩ 0 := by
  induction width generalizing value with
  | zero => rfl
  | succ width ih =>
    have shift : (value : Int) >>> 8 = ((value / 256 : Nat) : Int) := by
      rw [← Int.natCast_shiftRight, Nat.shiftRight_eq_div_pow]
    rw [show width.succ * 8 = 8 + width * 8 by omega,
      integerBits_little_append _ _ _ (by decide), integerBits_single_octet, shift, ih, byteBits]
    simpa only [littleOctets, List.singleton_append] using
      (toBits_wire_append [UInt8.ofNat value] (littleOctets (value / 256) width)).symm

theorem octetSegment (value : Nat) :
    integerSegment (.integer value) (.integer 8) 1 false = .ok (wireBytes [UInt8.ofNat value]) := by
  have bits : integerSegment (.integer value) (.integer 8) 1 false =
      .ok (ofBits (integerBits (value : Int) 8 false)) := integerSegment_bits _ 8
  simp only [bits, byteBits, ofBits_toBits_aligned, wireBytes]

theorem littleSegment (value width : Nat) :
    integerSegment (.integer value) (.integer (width * 8 : Nat)) 1 true =
      .ok (wireBytes (littleOctets value width)) := by
  have nonnegative : (0 : Int) ≤ (width : Int) * 8 := by omega
  have naturalWidth : ((width : Int) * 8).toNat = width * 8 := by omega
  simp [integerSegment, nonnegative, naturalWidth, positionalBits, ofBits_toBits_aligned, wireBytes]

/-- The two emitted length octets recover the entire length in the wire domain. -/
theorem payload_length_exact (length : Nat) (fits : length ≤ 65535) :
    (UInt8.ofNat length).toNat + 256 * (UInt8.ofNat (length / 256)).toNat = length := by
  have high : length / 256 < 256 := by omega
  simp only [UInt8.toNat_ofNat']
  change length % 256 + 256 * (length / 256 % 256) = length
  rw [Nat.mod_eq_of_lt high]
  omega

theorem segmentBytes (bytes : List UInt8) :
    binarySegment (wireBytes bytes) (.atom "all") 8 = .ok (wireBytes bytes) :=
  binarySegment_aligned _

theorem appendBytes (first rest : List UInt8) :
    append (wireBytes first) (wireBytes rest) = .ok (wireBytes (first ++ rest)) :=
  append_bytes first rest

/-- The wire representation uses the full value of each length octet. -/
def frameBytes (sequence tag : Nat) (payload : List UInt8) : List UInt8 :=
  littleOctets sequence 4 ++ [UInt8.ofNat tag] ++ littleOctets payload.length 2 ++ payload

theorem frame_emits (sequence tag : Nat) (payload : List UInt8) (fits : payload.length ≤ 65535) :
    «frame/3» (.integer sequence) (.integer tag) (wireBytes payload) =
      .ok (wireBytes (frameBytes sequence tag payload)) := by
  have lengthFits : ¬ (65535 : Int) < (payload.length : Int) := by omega
  have sequenceSegment : integerSegment (.integer sequence) (.integer 32) 1 true =
      .ok (wireBytes (littleOctets sequence 4)) := littleSegment sequence 4
  have lengthSegment : integerSegment (.integer payload.length) (.integer 16) 1 true =
      .ok (wireBytes (littleOctets payload.length 2)) := littleSegment payload.length 2
  simp [«frame/3», frameBytes, byteSize_wireBytes, lengthFits, sequenceSegment, lengthSegment,
    octetSegment, segmentBytes, appendBytes, Except.bind, List.append_assoc]

theorem divide (n divisor : Nat) (positive : 0 < divisor) :
    Erlang.erlang.«div/2» (.integer n) (.integer divisor) =
      .ok (.integer (n / divisor : Nat)) := by
  rw [Erlang.erlang.«div/2_nonneg» _ _ (by omega) (by omega), Int.natCast_ediv]

theorem reference_bytes (sequence tag : Nat) (payload : List UInt8) :
    «positional_octets/3» (.integer sequence) (.integer tag) (wireBytes payload) =
      .ok (wireBytes (frameBytes sequence tag payload)) := by
  have divide256 (n : Nat) : Erlang.erlang.«div/2» (.integer n) (.integer 256) =
      .ok (.integer (n / 256 : Nat)) := divide n 256 (by decide)
  have divide65536 : Erlang.erlang.«div/2» (.integer sequence) (.integer 65536) =
      .ok (.integer (sequence / 65536 : Nat)) := divide sequence 65536 (by decide)
  have divide16777216 : Erlang.erlang.«div/2» (.integer sequence) (.integer 16777216) =
      .ok (.integer (sequence / 16777216 : Nat)) := divide sequence 16777216 (by decide)
  simp only [«positional_octets/3», byteSize_wireBytes, divide256, divide65536, divide16777216,
    Lynx.Except.ok_bind, octetSegment, segmentBytes, appendBytes, Except.bind]
  simp [frameBytes, littleOctets, Nat.div_div_eq_div_mul]

theorem termBytes (value : Term) (aligned : Erlang.erlang.«is_binary/1» value = .ok Term.true) :
    ∃ bytes, value = wireBytes bytes := by
  cases value <;> simp [Erlang.erlang.«is_binary/1», Term.true, Term.false] at aligned
  rename_i storage tail _
  by_cases zero : tail = 0
  · subst tail
    rcases storage with ⟨⟨bytes⟩⟩
    exact ⟨bytes, rfl⟩
  · simp [zero] at aligned

theorem natural (value : Term)
    (integral : Erlang.erlang.«is_integer/1» value = .ok Term.true)
    (nonnegative : Erlang.erlang.«>=/2» value (.integer 0) = .ok Term.true) :
    ∃ n : Nat, value = .integer n := by
  cases value <;> simp [Erlang.erlang.«is_integer/1», Term.true, Term.false] at integral
  rename_i value
  by_cases nonneg : 0 ≤ value
  · obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le nonneg
    exact ⟨n, rfl⟩
  · simp [nonneg, Term.true, Term.false] at nonnegative

theorem emits (sequence tag payload : Term)
    (input : «typed_frame_writer_emits_positional_octets:requires/3» sequence tag payload = .ok Term.true) :
    «typed_frame_writer_emits_positional_octets:ensures/3» sequence tag payload = .ok Term.true := by
  simp only [«typed_frame_writer_emits_positional_octets:requires/3», Term.true,
    Lynx.Except.andAlso_eq_true] at input
  obtain ⟨⟨⟨⟨⟨⟨⟨sequenceInteger, sequenceNonnegative⟩, _⟩, tagInteger⟩, tagNonnegative⟩, _⟩,
    binary⟩, limit⟩ := input
  obtain ⟨sequence, rfl⟩ := natural _ sequenceInteger sequenceNonnegative
  obtain ⟨tag, rfl⟩ := natural _ tagInteger tagNonnegative
  obtain ⟨bytes, rfl⟩ := termBytes _ binary
  have fits : bytes.length ≤ 65535 := by
    simp [byteSize_wireBytes, Term.false] at limit
    omega
  rw [«typed_frame_writer_emits_positional_octets:ensures/3», frame_emits _ _ _ fits,
    Lynx.Except.ok_bind, reference_bytes, Lynx.Except.ok_bind]
  exact Erlang.erlang.«=:=/2_self» _

def decimalBytes (n : Int) : List UInt8 := Lynx.Conversions.signedRadix 10 n

private theorem decimalSegment (n : Int) :
    Erlang.erlang.«integer_to_binary/1» (.integer n) = .ok (wireBytes (decimalBytes n)) := rfl

private theorem messagePrefix :
    integerSegment (.integer 34750740728612276463268029343370776178091937326466389896764614688)
      (.integer 216) 1 false = .ok (wireBytes "TypedFrames payload length ".toUTF8.data.toList) := by cbv

private theorem messageSuffix :
    integerSegment (.integer 794356637622881113517365412414127702723615348038701364521)
      (.integer 192) 1 false = .ok (wireBytes " exceeds u16 max (65535)".toUTF8.data.toList) := by cbv

def overflowMessage (length : Nat) : Term :=
  wireBytes ("TypedFrames payload length ".toUTF8.data.toList ++ decimalBytes length ++
    " exceeds u16 max (65535)".toUTF8.data.toList)

/-- An oversized payload raises an `ArgumentError` that binds its message. The
statement names the bindings, not the order the generated map lists them in. -/
theorem frame_rejects (sequence tag : Term) (payload : List UInt8) (oversized : 65535 < payload.length) :
    ∃ entries, «frame/3» sequence tag (wireBytes payload) = .error (.error (.map entries)) ∧
      ∀ q, Term.mapLookup entries q =
        Term.mapLookup (GridCodecProofs.argumentErrorBindings (overflowMessage payload.length)) q := by
  have tooLong : (65535 : Int) < (payload.length : Int) := by omega
  simp only [«frame/3», byteSize_wireBytes, tooLong, decimalSegment, messagePrefix, messageSuffix,
    segmentBytes, appendBytes, Except.bind, Erlang.erlang.«>/2_integers», ite_true, Term.true,
    Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
  refine ⟨_, rfl, ?_⟩
  simp only [GridCodecProofs.argumentErrorBindings, overflowMessage]
  map_lookups

theorem overflow (payload : Term)
    (input : «typed_frame_writer_rejects_every_oversized_payload:requires/1» payload = .ok Term.true) :
    «typed_frame_writer_rejects_every_oversized_payload:ensures/1» payload = .ok Term.true := by
  simp only [«typed_frame_writer_rejects_every_oversized_payload:requires/1», Term.true,
    Lynx.Except.andAlso_eq_true] at input
  obtain ⟨binary, limit⟩ := input
  obtain ⟨bytes, rfl⟩ := termBytes _ binary
  have oversized : 65535 < bytes.length := by
    simp [byteSize_wireBytes, Term.false] at limit
    omega
  obtain ⟨entries, rejects, fields⟩ := frame_rejects (.integer 0) (.integer 0) _ oversized
  have keys := GridCodecProofs.keysOf _ _ fields
  simp [«typed_frame_writer_rejects_every_oversized_payload:ensures/1», «outcome/1»,
    «overflow_reason/1», rejects, Lynx.Except.tryWith,
    Lynx.Exception.classTerm, Lynx.Exception.reason, ↓keys, GridCodecProofs.argumentErrorBindings,
    Term.getMapKeys, byteSize_wireBytes,
    decimalSegment, messagePrefix, messageSuffix, segmentBytes, appendBytes, Except.bind,
    overflowMessage, List.append_assoc]

end GridCodecProofs.TypedFrameWriter
