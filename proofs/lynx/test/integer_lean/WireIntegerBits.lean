module

public import GridCodecProofs

@[expose] public section

namespace GridCodecProofs

open Lynx.Term.Bitstring

/-- Interpret a list of octets by positional arithmetic, starting with the low octet. -/
def littleOctets : List UInt8 → Nat
  | [] => 0
  | byte :: rest => byte.toNat + 256 * littleOctets rest

/-- Interpret a list of octets by positional arithmetic, starting with the high octet. -/
def bigOctets (bytes : List UInt8) : Nat :=
  bytes.foldl (fun value byte => value * 256 + byte.toNat) 0

private def leWeight (length : Nat) (bit : Bool × Nat) : Nat :=
  if bit.1 then
    2 ^ (bit.2 / 8 * 8 + (min 8 (length - bit.2 / 8 * 8) - 1 - bit.2 % 8))
  else 0

private theorem foldWeight (bits : List (Bool × Nat)) (length acc : Nat) :
    bits.foldl (fun value bit => value + leWeight length bit) acc =
      acc + (bits.map (leWeight length)).sum := by
  induction bits generalizing acc with
  | nil => simp
  | cons bit rest ih => simp [ih, Nat.add_assoc]

private theorem decodeLittleWeights (bits : List Bool) :
    decodeInteger bits true = (bits.zipIdx.map (leWeight bits.length)).sum := by
  have step (value : Nat) (bit : Bool × Nat) :
      (if bit.1 then value + 2 ^ (bit.2 / 8 * 8 +
        (min 8 (bits.length - bit.2 / 8 * 8) - 1 - bit.2 % 8)) else value) =
        value + leWeight bits.length bit := by
    rcases bit with ⟨flag, index⟩
    cases flag <;> simp [leWeight]
  simp only [decodeInteger, ↓reduceIte, step, foldWeight, Nat.zero_add]

private theorem oneOctetEndian (bits : List Bool) (width : bits.length = 8) :
    decodeInteger bits true = decodeInteger bits false := by
  obtain ⟨a, b, c, d, e, f, g, h, rfl⟩ := eight_bits width
  have bitWeight (flag : Bool) (weight : Nat) : (if flag then weight else 0) =
      flag.toNat * weight := by cases flag <;> simp
  rw [decodeLittleWeights]
  simp [decodeInteger, List.zipIdx, leWeight, bitWeight]
  omega

private theorem shiftOctetWeight (length : Nat) (bit : Bool × Nat) :
    leWeight (8 + length) (bit.1, 8 + bit.2) = 256 * leWeight length bit := by
  rcases bit with ⟨flag, index⟩
  have quotient : (8 + index) / 8 * 8 = 8 + index / 8 * 8 := by omega
  have remainder : (8 + index) % 8 = index % 8 := by omega
  cases flag
  · rfl
  · simp only [leWeight, ↓reduceIte]
    rw [quotient, remainder, show 8 + length - (8 + index / 8 * 8) = length - index / 8 * 8 by omega,
      Nat.add_assoc, Nat.pow_add]

private theorem sumScaled {α : Type} (xs : List α) (f : α → Nat) (scale : Nat) :
    (xs.map (fun x => scale * f x)).sum = scale * (xs.map f).sum := by
  induction xs with
  | nil => simp
  | cons x xs ih => simp [ih, Nat.mul_add]

/-- Little-endian decoding consumes the first octet at weight one. -/
private theorem decodeLittleCons (head tail : List Bool) (width : head.length = 8) :
    decodeInteger (head ++ tail) true = decodeInteger head false + 256 * decodeInteger tail true := by
  rw [← oneOctetEndian head width]
  simp only [decodeLittleWeights, List.zipIdx_append, List.length_append, width, Nat.zero_add,
    List.map_append, List.sum_append]
  congr 1
  · congr 1
    apply List.map_congr_left
    intro bit member
    have index : bit.2 < 8 := by simpa [width] using List.snd_lt_of_mem_zipIdx member
    have quotient : bit.2 / 8 = 0 := by omega
    simp [leWeight, quotient]
  · have indices : tail.zipIdx 8 = tail.zipIdx.map (Prod.map id (· + 8)) :=
      (List.map_snd_add_zipIdx_eq_zipIdx (l := tail) (n := 8) (k := 0)).symm
    rw [indices, List.map_map]
    have shifted : ∀ flag : Bool × Nat,
        leWeight (8 + tail.length) (flag.1, flag.2 + 8) = 256 * leWeight tail.length flag := by
      intro flag
      simpa only [Nat.add_comm 8 flag.2] using shiftOctetWeight tail.length flag
    have weights : leWeight (8 + tail.length) ∘ Prod.map id (· + 8) =
        fun bit => 256 * leWeight tail.length bit := by
      funext bit
      exact shifted bit
    rw [weights, sumScaled]

private theorem decodeLittleOctets (bytes : List UInt8) :
    decodeInteger (toBits ⟨bytes.toArray⟩ 0) true = littleOctets bytes := by
  induction bytes with
  | nil => rfl
  | cons byte rest ih =>
    have joined := toBits_wire_append [byte] rest
    rw [show byte :: rest = [byte] ++ rest from rfl, joined]
    rw [decodeLittleCons _ _ (by rw [aligned_bit_length]; rfl), decodeInteger_wireByte, ih]
    rfl

/-- Match a whole-octet integer in either endian and preserve every remaining byte. -/
theorem matchInteger_wireOctets (field tail : List UInt8) (size : Nat) (width : field.length = size)
    (signed little : Bool) :
    let raw := if little then littleOctets field else bigOctets field
    let value : Int := if signed && size * 8 > 0 && raw ≥ 2 ^ (size * 8 - 1)
      then (raw : Int) - (2 : Int) ^ (size * 8) else raw
    matchInteger (wireBytes (field ++ tail)) (.integer (size * 8 : Nat)) 1 signed little =
      some (.integer value, wireBytes tail) := by
  let bits := toBits ⟨field.toArray⟩ 0
  let rest := toBits ⟨tail.toArray⟩ 0
  have joined : ofBits (bits ++ rest) = wireBytes (field ++ tail) :=
    ofBits_append_wireBytes field tail
  have bitWidth : bits.length = size * 8 := by
    simpa [bits, ByteArray.size, width] using aligned_bit_length ⟨field.toArray⟩
  have decodeBig : decodeInteger bits false = bigOctets field := by
    have matched := matchInteger_bytes field tail (valid_aligned _) (size * 8 : Nat)
      (by simp [width, Int.natCast_mul])
    change matchInteger (wireBytes (field ++ tail)) (.integer (size * 8 : Nat)) 1 false false =
      some (.integer (bigOctets field), wireBytes tail) at matched
    rw [← joined] at matched
    rw [show (size * 8 : Nat) = bits.length by omega] at matched
    have actual := matchInteger_prefix bits rest
    rw [actual] at matched
    exact Int.ofNat.inj (Lynx.Term.integer.inj (congrArg Prod.fst (Option.some.inj matched)))
  have decodeRaw : decodeInteger bits little = (if little then littleOctets field else bigOctets field) := by
    cases little
    · exact decodeBig
    · exact decodeLittleOctets field
  rw [← joined, ← bitWidth, ← ofBits_wireBytes tail]
  change matchInteger (ofBits (bits ++ rest)) (.integer bits.length) 1 signed little = _
  simp only [matchInteger, ofBits, pack_toBits]
  simp [decodeRaw, rest]

end GridCodecProofs
