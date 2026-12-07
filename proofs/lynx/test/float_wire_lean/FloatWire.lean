module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.FloatWireTest

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.FloatWire

open Lynx
open Lynx.Term.Bitstring
open GridCodecProofs
open Elixir.GridCodec.Lynx.FloatWireTest

/-- Codec field writers look up `:x` in a one-entry map. -/
theorem lookupX (t : Term) : Term.getMapKeys [.atom "x"] (.map [(.atom "x", t)]) = [t] := by
  simp [Term.getMapKeys]

/-- A missing `:x` finds nothing. -/
theorem lookupEmpty : Term.getMapKeys [.atom "x"] (.map []) = [] := by
  simp [Term.getMapKeys]

/-- Every finite float has a 64-bit binary64 segment. -/
theorem float64Ok (v : Term.FiniteFloat) (little : Bool) :
    ∃ bits : List Bool, bits.length = 64 ∧ floatSegment (.float v) 64 little = .ok (ofBits bits) :=
  ⟨_, integerBits_length _ _ _, rfl⟩

/-- Every finite float has a 32-bit binary32 segment (rounded, overflowing to infinity). -/
theorem float32Ok (v : Term.FiniteFloat) (little : Bool) :
    ∃ bits : List Bool, bits.length = 32 ∧ floatSegment (.float v) 32 little = .ok (ofBits bits) :=
  ⟨_, integerBits_length _ _ _, rfl⟩

/-- An n-byte segment of an n-byte binary is that binary. -/
theorem segmentAligned (bytes : ByteArray) (n : Nat) (size : bytes.size = n) :
    binarySegment (.bitstring bytes 0 (valid_aligned _)) (.integer n) 8 =
      .ok (.bitstring bytes 0 (valid_aligned _)) := by
  rw [← ofBits_toBits_aligned bytes]
  exact segmentOfBits n _ (by rw [aligned_bit_length, size])

/-- `binary-size(8)` and `binary-size(4)` over built bits and over literals. -/
theorem bits8 (bits : List Bool) (size : bits.length = 64) :
    binarySegment (ofBits bits) (.integer 8) 8 = .ok (ofBits bits) := segmentOfBits 8 bits size

theorem bits4 (bits : List Bool) (size : bits.length = 32) :
    binarySegment (ofBits bits) (.integer 4) 8 = .ok (ofBits bits) := segmentOfBits 4 bits size

theorem bytes8 (bytes : ByteArray) (size : bytes.size = 8) :
    binarySegment (.bitstring bytes 0 (valid_aligned _)) (.integer 8) 8 =
      .ok (.bitstring bytes 0 (valid_aligned _)) := segmentAligned bytes 8 size

theorem bytes4 (bytes : ByteArray) (size : bytes.size = 4) :
    binarySegment (.bitstring bytes 0 (valid_aligned _)) (.integer 4) 8 =
      .ok (.bitstring bytes 0 (valid_aligned _)) := segmentAligned bytes 4 size

/-- The finite binary64 value whose encoding is `w`. -/
def finite64 (w : Nat) (hx : w / 2 ^ 52 % 2048 < 2047) : Term.FiniteFloat :=
  ⟨w / 2 ^ 63 != 0, ⟨w / 2 ^ 52 % 2048, hx⟩, ⟨w % 2 ^ 52, Nat.mod_lt _ (by decide)⟩⟩

/-- A 64-bit word reads as the float it encodes, or fails on infinities and NaNs. -/
theorem matchFloat64 (w : Nat) (h : w < 2 ^ 64) :
    matchFloat (ofBits (integerBits (w : Int) 64 false)) 64 false =
      if hx : w / 2 ^ 52 % 2048 < 2047 then some (.float (finite64 w hx), ofBits []) else none := by
  have m := matchInteger_big w 64 0
  simp only [Nat.add_zero, Nat.shiftRight_zero, Nat.mod_eq_of_lt h] at m
  have m' : matchInteger (ofBits (integerBits (w : Int) 64 false)) (.integer 64) 1 false false =
      some (.integer w, ofBits []) := m
  simp only [matchFloat, m']
  by_cases hx : w / 2 ^ 52 % 2048 < 2047
  · simp [hx, finite64]
  · simp [hx]

/-- `from_bits/1` on every 64-bit word. -/
theorem fromBits64 (w : Nat) (h : w < 2 ^ 64) :
    Elixir.GridCodec.Types.F64.«from_bits/1» (.integer w) =
      .ok (if hx : w / 2 ^ 52 % 2048 < 2047 then .float (finite64 w hx) else .atom "nil") := by
  have seg : integerSegment (.integer (w : Int)) (.integer 64) 1 false =
      .ok (ofBits (integerBits (w : Int) 64 false)) := by simp [integerSegment]
  simp only [Elixir.GridCodec.Types.F64.«from_bits/1», seg, Lynx.Except.ok_bind, matchFloat64 w h]
  by_cases hx : w / 2 ^ 52 % 2048 < 2047
  · simp only [dif_pos hx, extract_some]
    rfl
  · simp only [dif_neg hx]
    rfl

/-- `F32.from_bits/1` never raises on an integer. -/
theorem fromBits32Ok (x : Int) : ∃ t, Elixir.GridCodec.Types.F32.«from_bits/1» (.integer x) = .ok t := by
  have seg : integerSegment (.integer x) (.integer 32) 1 false =
      .ok (ofBits (integerBits x 32 false)) := by simp [integerSegment]
  simp only [Elixir.GridCodec.Types.F32.«from_bits/1», seg, Lynx.Except.ok_bind]
  unfold extract
  split
  · dsimp only; split <;> exact ⟨_, rfl⟩
  · exact ⟨_, rfl⟩

/-- `F64.from_bits/1` never raises on an integer. -/
theorem fromBits64Ok (x : Int) : ∃ t, Elixir.GridCodec.Types.F64.«from_bits/1» (.integer x) = .ok t := by
  have seg : integerSegment (.integer x) (.integer 64) 1 false =
      .ok (ofBits (integerBits x 64 false)) := by simp [integerSegment]
  simp only [Elixir.GridCodec.Types.F64.«from_bits/1», seg, Lynx.Except.ok_bind]
  unfold extract
  split
  · dsimp only; split <;> exact ⟨_, rfl⟩
  · exact ⟨_, rfl⟩

/-- `complete?(input, offset, size)` names a binary with `size` bytes at `offset`. -/
theorem completeInput (input offset : Term) (size : Nat)
    (valid : «complete?/3» input offset (.integer size) = .ok Term.true) :
    ∃ (bytes : List UInt8) (index : Nat),
      input = wireBytes bytes ∧ offset = .integer index ∧ index + size ≤ bytes.length := by
  cases input <;> simp [«complete?/3», Erlang.erlang.«is_binary/1»] at valid
  rename_i storage last proof
  have aligned : last = 0 := by
    by_cases same : last = 0
    · exact same
    · simp [same] at valid
  subst last
  cases offset <;> simp [Erlang.erlang.«is_integer/1»] at valid
  rename_i index
  rcases storage with ⟨⟨bytes⟩⟩
  have bounds : 0 ≤ index ∧ index + size ≤ (bytes.length : Int) := by
    by_cases start : 0 ≤ index <;>
      simp [start, Erlang.erlang.«byte_size/1», ByteArray.size] at valid ⊢ <;>
      exact valid
  obtain ⟨index, rfl⟩ := Int.eq_ofNat_of_zero_le bounds.1
  exact ⟨bytes, index, rfl, rfl, by omega⟩

/-- Eight- and four-byte words, in the literal sizes the generated code uses. -/
theorem word64 (bytes : List UInt8) (little : Bool) (fits : 8 ≤ bytes.length) :
    matchInteger (wireBytes bytes) (.integer 64) 1 false little =
      some (.integer (decodeInteger (toBits ⟨(bytes.take 8).toArray⟩ 0) little : Nat),
        wireBytes (bytes.drop 8)) := matchInteger_wireBytes bytes 8 little fits

theorem word32 (bytes : List UInt8) (little : Bool) (fits : 4 ≤ bytes.length) :
    matchInteger (wireBytes bytes) (.integer 32) 1 false little =
      some (.integer (decodeInteger (toBits ⟨(bytes.take 4).toArray⟩ 0) little : Nat),
        wireBytes (bytes.drop 4)) := matchInteger_wireBytes bytes 4 little fits

theorem endEmpty : matchEnd (wireBytes []) = true := rfl

/-- A float is never exactly `nil`. -/
theorem floatNotNil (f : Term.FiniteFloat) :
    Erlang.erlang.«=:=/2» (.float f) (.atom "nil") = .ok Term.false := by
  simp [Erlang.erlang.«=:=/2»]

/-- The law's `rem(div(word, 2^52), 2048) === 2047` is the reserved exponent. -/
theorem exponentTest (w : Nat) :
    ((w : Int) / 4503599627370496).tmod 2048 = 2047 ↔ ¬ (w / 4503599627370496 % 2048 < 2047) := by
  rw [Int.tmod_eq_emod_of_nonneg (by omega)]
  omega

/-- Re-encoding the float read from `w` writes `w` back. -/
theorem reencode64 (w : Nat) (h : w < 2 ^ 64) (hx : w / 2 ^ 52 % 2048 < 2047) :
    floatSegment (.float (finite64 w hx)) 64 false =
      integerSegment (.integer w) (.integer 64) 1 false := by
  have e : (if (w / 2 ^ 63 != 0) = true then 2 ^ 63 else 0) + w / 2 ^ 52 % 2048 * 2 ^ 52 +
      w % 2 ^ 52 = w := by
    by_cases s : w / 2 ^ 63 = 0 <;> simp [s] <;> omega
  show integerSegment (.integer (Int.ofNat _)) (.integer 64) 1 false = _
  exact congrArg (fun n : Nat => integerSegment (.integer (Int.ofNat n)) (.integer 64) 1 false) e

end GridCodecProofs.FloatWire
