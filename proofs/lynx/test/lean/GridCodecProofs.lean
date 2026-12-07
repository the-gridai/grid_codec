module

public import Lynx
public import Lynx.Modules.Erlang.erlang
public import Lynx.Modules.Erlang.binary

@[expose] public section

namespace GridCodecProofs

open Lynx.Term.Bitstring in
theorem aligned_bit_length (bytes : ByteArray) : (toBits bytes 0).length = bytes.size * 8 := by
  simp [toBits, bitSize]
  intro empty
  subst bytes
  rfl

def wireBytes (bytes : List UInt8) : Lynx.Term :=
  .bitstring ⟨bytes.toArray⟩ 0 (Lynx.Term.Bitstring.valid_aligned _)

theorem ofBits_wireBytes (bytes : List UInt8) :
    Lynx.Term.Bitstring.ofBits (Lynx.Term.Bitstring.toBits ⟨bytes.toArray⟩ 0) =
      wireBytes bytes := Lynx.Term.Bitstring.ofBits_toBits_aligned _

open Lynx.Term.Bitstring in
theorem ofBits_append_wireBytes (head tail : List UInt8) :
    ofBits (toBits ⟨head.toArray⟩ 0 ++ toBits ⟨tail.toArray⟩ 0) =
      wireBytes (head ++ tail) := by
  have joined := append_bits (toBits ⟨head.toArray⟩ 0) (toBits ⟨tail.toArray⟩ 0)
  rw [ofBits_wireBytes, ofBits_wireBytes] at joined
  exact Except.ok.inj (joined.symm.trans (append_bytes head tail))

theorem eight_bits {bits : List Bool} (width : bits.length = 8) :
    ∃ a b c d e f g h, bits = [a, b, c, d, e, f, g, h] := by
  rcases bits with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, _ | ⟨e, _ | ⟨f, _ | ⟨g, _ | ⟨h, _ | ⟨i, rest⟩⟩⟩⟩⟩⟩⟩⟩⟩
  all_goals simp_all

open Lynx.Term.Bitstring in
private theorem decodeInteger_le16 {low high : List Bool}
    (lowWidth : low.length = 8) (highWidth : high.length = 8) :
    decodeInteger (low ++ high) true = decodeInteger low false + 256 * decodeInteger high false := by
  obtain ⟨a, b, c, d, e, f, g, h, rfl⟩ := eight_bits lowWidth
  obtain ⟨i, j, k, l, m, n, o, p, rfl⟩ := eight_bits highWidth
  have addWeight (bit : Bool) (value weight : Nat) :
      (if bit then value + weight else value) = value + weight * bit.toNat := by
    cases bit <;> simp
  have bitValue (bit : Bool) : (if bit then 1 else 0) = bit.toNat := by cases bit <;> rfl
  simp [decodeInteger, List.zipIdx, addWeight, bitValue]
  omega

open Lynx.Term.Bitstring in
theorem decodeInteger_wireByte (byte : UInt8) :
    decodeInteger (toBits ⟨#[byte]⟩ 0) false = byte.toNat := by
  have matched := matchInteger_prefix (toBits ⟨#[byte]⟩ 0) []
  have width : (toBits ⟨#[byte]⟩ 0).length = 8 := by
    rw [aligned_bit_length]; rfl
  rw [List.append_nil, width, ofBits_toBits_aligned] at matched
  change matchInteger (wireBytes [byte]) (.integer 8) 1 false false =
    some (.integer (decodeInteger (toBits ⟨#[byte]⟩ 0) false), ofBits []) at matched
  have expected : matchInteger (wireBytes [byte]) (.integer 8) 1 false false =
      some (.integer byte.toNat, wireBytes []) := matchInteger_byte byte [] _
  rw [expected] at matched
  have same := Lynx.Term.integer.inj (congrArg Prod.fst (Option.some.inj matched))
  exact_mod_cast same.symm

open Lynx.Term.Bitstring in
theorem matchInteger_wireLE16 (low high : UInt8) (rest : List UInt8) :
    matchInteger (wireBytes (low :: high :: rest)) (.integer 16) 1 false true =
      some (.integer ((low.toNat : Int) + 256 * (high.toNat : Int)), wireBytes rest) := by
  let lowBits := toBits ⟨#[low]⟩ 0
  let highBits := toBits ⟨#[high]⟩ 0
  let restBits := toBits ⟨rest.toArray⟩ 0
  have lowWidth : lowBits.length = 8 := by dsimp [lowBits]; rw [aligned_bit_length]; rfl
  have highWidth : highBits.length = 8 := by dsimp [highBits]; rw [aligned_bit_length]; rfl
  have joined :
      ofBits ((lowBits ++ highBits) ++ restBits) = wireBytes (low :: high :: rest) := by
    rw [List.append_assoc]
    have eq := ofBits_append_wireBytes [low] (high :: rest)
    have highRest : highBits ++ restBits = toBits ⟨(high :: rest).toArray⟩ 0 := by
      have joined := ofBits_append_wireBytes [high] rest
      have unpack := congrArg (fun (term : Lynx.Term) => match term with | .bitstring bytes last _ => toBits bytes last | _ => []) joined
      simpa only [ofBits, wireBytes, pack_toBits, List.singleton_append] using unpack
    rw [highRest]
    exact eq
  let field := lowBits ++ highBits
  have width : field.length = 16 := by simp [field, lowWidth, highWidth]
  have result :
      matchInteger (ofBits (field ++ restBits)) (.integer 16) 1 false true =
        some (.integer (decodeInteger field true), ofBits restBits) := by
    simp only [matchInteger, ofBits, pack_toBits]
    simp [← width]
  dsimp only [field] at result
  rw [joined, decodeInteger_le16 lowWidth highWidth] at result
  simp only [lowBits, highBits, decodeInteger_wireByte, restBits, ofBits_wireBytes,
    Int.natCast_add, Int.natCast_mul] at result
  exact result

open Lynx.Term.Bitstring in
theorem integerBits_little_append (value : Int) (left right : Nat) (aligned : left % 8 = 0) :
    integerBits value (left + right) true =
      integerBits value left true ++ integerBits (value >>> left) right true := by
  simp only [integerBits, ↓reduceIte, List.range_add, List.map_append, List.map_map, Function.comp_def]
  congr 1
  · apply List.map_congr_left
    intro i member
    have before := List.mem_range.mp member
    have fitsLeft : 8 ≤ left - i / 8 * 8 := by omega
    have fitsWhole : 8 ≤ left + right - i / 8 * 8 := by omega
    simp only [Nat.min_eq_left fitsLeft, Nat.min_eq_left fitsWhole]
  · apply List.map_congr_left
    intro i _
    have block : (left + i) / 8 * 8 = left + i / 8 * 8 := by omega
    have inside : (left + i) % 8 = i % 8 := by omega
    have remaining : left + right - (left + i / 8 * 8) = right - i / 8 * 8 := by omega
    rw [← Int.shiftRight_add, block, inside, remaining, Nat.add_assoc]

open Lynx.Term.Bitstring in
theorem integerBits_single_octet (value : Int) :
    integerBits value 8 true = integerBits value 8 false := by
  simp only [integerBits, Bool.false_eq_true, ↓reduceIte]
  apply List.map_congr_left
  intro i member
  have index := List.mem_range.mp member
  simp [show i / 8 = 0 by omega, show i % 8 = i by omega]

open Lynx.Term.Bitstring in
theorem integerBits_wireLE16 (value : Int) (nonnegative : 0 ≤ value) :
    integerBits value 16 true =
      integerBits (value % 256) 8 false ++ integerBits (value / 256) 8 false := by
  obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le nonnegative
  have low := integerBits_decodeInteger (integerBits (n : Int) 8 false)
  rw [decodeInteger_integerBits, integerBits_length] at low
  have lowByte : integerBits ((n : Int) % 256) 8 false = integerBits (n : Int) 8 false := by
    change integerBits ((n : Int) % (256 : Nat)) 8 false = _
    rw [← Int.natCast_emod]
    simpa only [Nat.reducePow] using low
  have highByte : (n : Int) / (256 : Int) = (n : Int) >>> 8 := by
    rw [← Int.natCast_shiftRight, Nat.shiftRight_eq_div_pow]
    exact (Int.natCast_ediv n 256).symm
  rw [lowByte, highByte]
  change integerBits (n : Int) (8 + 8) true = _
  rw [integerBits_little_append (n : Int) 8 8 (by decide),
    integerBits_single_octet, integerBits_single_octet]

open Lynx.Term.Bitstring in
theorem integerBits_wireLE32 (value : Int) (nonnegative : 0 ≤ value) :
    integerBits value 32 true =
      integerBits (value % 256) 8 false ++ integerBits (value / 256) 8 false ++
        integerBits (value / 65536 % 256) 8 false ++ integerBits (value / 65536 / 256) 8 false := by
  have shift : value >>> 16 = value / 65536 := by
    obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le nonnegative
    rw [← Int.natCast_shiftRight, Nat.shiftRight_eq_div_pow]
    exact (Int.natCast_ediv n 65536).symm
  have words : integerBits value 32 true =
      integerBits value 16 true ++ integerBits (value >>> 16) 16 true :=
    integerBits_little_append value 16 16 (by decide)
  rw [words, shift, integerBits_wireLE16 value nonnegative,
    integerBits_wireLE16 (value / 65536) (by omega)]
  simp only [List.append_assoc]

open Lynx.Term.Bitstring in
theorem toBits_wire_append (head tail : List UInt8) :
    toBits ⟨(head ++ tail).toArray⟩ 0 = toBits ⟨head.toArray⟩ 0 ++ toBits ⟨tail.toArray⟩ 0 := by
  have joined := ofBits_append_wireBytes head tail
  have unpacked := congrArg (fun term : Lynx.Term =>
    match term with | .bitstring data last _ => toBits data last | _ => []) joined
  simpa only [ofBits, wireBytes, pack_toBits] using unpacked.symm

open Lynx.Term.Bitstring in
private theorem decodeInteger_le32 {a b c d : List Bool}
    (wa : a.length = 8) (wb : b.length = 8) (wc : c.length = 8) (wd : d.length = 8) :
    decodeInteger (a ++ b ++ c ++ d) true =
      decodeInteger a false + 256 * decodeInteger b false +
        65536 * decodeInteger c false + 16777216 * decodeInteger d false := by
  obtain ⟨a0, a1, a2, a3, a4, a5, a6, a7, rfl⟩ := eight_bits wa
  obtain ⟨b0, b1, b2, b3, b4, b5, b6, b7, rfl⟩ := eight_bits wb
  obtain ⟨c0, c1, c2, c3, c4, c5, c6, c7, rfl⟩ := eight_bits wc
  obtain ⟨d0, d1, d2, d3, d4, d5, d6, d7, rfl⟩ := eight_bits wd
  have addWeight (bit : Bool) (value weight : Nat) :
      (if bit then value + weight else value) = value + weight * bit.toNat := by
    cases bit <;> simp
  have bitValue (bit : Bool) : (if bit then 1 else 0) = bit.toNat := by cases bit <;> rfl
  simp [decodeInteger, List.zipIdx, addWeight, bitValue]
  omega

open Lynx.Term.Bitstring in
theorem matchInteger_wireLE32 (a b c d : UInt8) (rest : List UInt8) :
    matchInteger (wireBytes (a :: b :: c :: d :: rest)) (.integer 32) 1 false true =
      some (.integer ((a.toNat : Int) + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat),
        wireBytes rest) := by
  let field := toBits ⟨#[a, b, c, d]⟩ 0
  let tail := toBits ⟨rest.toArray⟩ 0
  have joined : ofBits (field ++ tail) = wireBytes (a :: b :: c :: d :: rest) :=
    ofBits_append_wireBytes [a, b, c, d] rest
  have width : field.length = 32 := by dsimp [field]; rw [aligned_bit_length]; rfl
  have word :
      matchInteger (ofBits (field ++ tail)) (.integer 32) 1 false true =
        some (.integer (decodeInteger field true), ofBits tail) := by
    simp only [matchInteger, ofBits, pack_toBits]
    simp [← width]
  have byteWidth (byte : UInt8) : (toBits ⟨#[byte]⟩ 0).length = 8 := by
    rw [aligned_bit_length]
    rfl
  have splitField : field =
      toBits ⟨#[a]⟩ 0 ++ toBits ⟨#[b]⟩ 0 ++ toBits ⟨#[c]⟩ 0 ++ toBits ⟨#[d]⟩ 0 := by
    have first := toBits_wire_append [a, b, c] [d]
    have second := toBits_wire_append [a, b] [c]
    have third := toBits_wire_append [a] [b]
    simp only [List.cons_append, List.nil_append] at first second third
    rw [second, third] at first
    exact first
  rw [joined, splitField, decodeInteger_le32 (byteWidth a) (byteWidth b) (byteWidth c) (byteWidth d)] at word
  simpa only [decodeInteger_wireByte, tail, ofBits_wireBytes, Int.natCast_add, Int.natCast_mul,
    show ((256 : Nat) : Int) = 256 from rfl,
    show ((65536 : Nat) : Int) = 65536 from rfl,
    show ((16777216 : Nat) : Int) = 16777216 from rfl] using word

open Lynx.Term.Bitstring in
theorem matchBinary_byte_prefix (head tail : List UInt8) :
    matchBinary (wireBytes (head ++ tail)) (.integer head.length) 8 =
      some (wireBytes head, wireBytes tail) := by
  let headBits := toBits ⟨head.toArray⟩ 0
  let tailBits := toBits ⟨tail.toArray⟩ 0
  have whole : wireBytes (head ++ tail) = ofBits (headBits ++ tailBits) :=
    (ofBits_append_wireBytes head tail).symm
  have width : headBits.length = head.length * 8 := by
    simpa [headBits, ByteArray.size] using aligned_bit_length ⟨head.toArray⟩
  rw [whole]
  simp only [matchBinary_eq_bitwise, ofBits, pack_toBits]
  simp [← width]
  exact ⟨ofBits_wireBytes head, ofBits_wireBytes tail⟩

theorem matchBinary_wireBytes (bytes : List UInt8) (length : Nat) (fits : length ≤ bytes.length) :
    Lynx.Term.Bitstring.matchBinary (wireBytes bytes) (.integer length) 8 =
      some (wireBytes (bytes.take length), wireBytes (bytes.drop length)) := by
  have result := matchBinary_byte_prefix (bytes.take length) (bytes.drop length)
  rwa [List.take_append_drop, List.length_take, Nat.min_eq_left fits] at result

open Lynx.Term.Bitstring in
/-- An unsigned `width`-byte integer read from a binary depends only on its first
`width` bytes and leaves the rest. -/
theorem matchInteger_wireBytes (bytes : List UInt8) (width : Nat) (little : Bool)
    (fits : width ≤ bytes.length) :
    matchInteger (wireBytes bytes) (.integer ((width * 8 : Nat) : Int)) 1 false little =
      some (.integer (decodeInteger (toBits ⟨(bytes.take width).toArray⟩ 0) little : Nat),
        wireBytes (bytes.drop width)) := by
  have whole : wireBytes bytes =
      ofBits (toBits ⟨(bytes.take width).toArray⟩ 0 ++ toBits ⟨(bytes.drop width).toArray⟩ 0) := by
    have joined := (ofBits_append_wireBytes (bytes.take width) (bytes.drop width)).symm
    rwa [List.take_append_drop] at joined
  have size : (toBits ⟨(bytes.take width).toArray⟩ 0).length = width * 8 := by
    simpa [ByteArray.size, Nat.min_eq_left fits] using
      aligned_bit_length ⟨(bytes.take width).toArray⟩
  have word : ∀ head tail : List Bool,
      matchInteger (ofBits (head ++ tail)) (.integer head.length) 1 false little =
        some (.integer (decodeInteger head little : Nat), ofBits tail) := by
    intro head tail
    simp only [matchInteger, ofBits, pack_toBits]
    simp
  rw [whole, ← size, word, ofBits_wireBytes]

theorem byteSize_wireBytes (bytes : List UInt8) :
    Erlang.erlang.«byte_size/1» (wireBytes bytes) = .ok (.integer bytes.length) := by
  simp [wireBytes, Erlang.erlang.«byte_size/1», ByteArray.size]

theorem binaryPart_wireBytes (bytes : List UInt8) (start length : Nat)
    (fits : start + length ≤ bytes.length) :
    Erlang.erlang.«binary_part/3» (wireBytes bytes) (.integer start) (.integer length) =
      .ok (wireBytes ((bytes.drop start).take length)) := by
  have extracted : (⟨bytes.toArray⟩ : ByteArray).extract start (start + length) =
      ⟨((bytes.drop start).take length).toArray⟩ := by
    apply ByteArray.ext
    apply Array.toList_inj.mp
    simp [ByteArray.data_extract, List.extract_eq_take_drop]
  simp [Erlang.erlang.«binary_part/3», wireBytes, Int.not_lt.mpr (Int.natCast_nonneg length),
    ← Int.natCast_add, fits, extracted, ByteArray.size]

/-- A bounded byte window has the same contents in bit syntax and `binary_part/3`. -/
theorem wireSlice (bytes : List UInt8) (start width : Int)
    (nonnegative : 0 ≤ start) (widthNonnegative : 0 ≤ width)
    (fits : start + width ≤ (bytes.length : Int)) :
    Lynx.Term.Bitstring.matchBinary (wireBytes bytes) (.integer start) 8 =
      some (wireBytes (bytes.take start.toNat), wireBytes (bytes.drop start.toNat)) ∧
    Lynx.Term.Bitstring.matchBinary (wireBytes (bytes.drop start.toNat)) (.integer width) 8 =
      some (wireBytes ((bytes.drop start.toNat).take width.toNat),
        wireBytes ((bytes.drop start.toNat).drop width.toNat)) ∧
    Erlang.erlang.«binary_part/3» (wireBytes bytes) (.integer start) (.integer width) =
      .ok (wireBytes ((bytes.drop start.toNat).take width.toNat)) := by
  have first := matchBinary_wireBytes bytes start.toNat (by omega)
  have second := matchBinary_wireBytes (bytes.drop start.toNat) width.toNat (by
    rw [List.length_drop]
    omega)
  have part := binaryPart_wireBytes bytes start.toNat width.toNat (by omega)
  rw [Int.toNat_of_nonneg nonnegative] at first part
  rw [Int.toNat_of_nonneg widthNonnegative] at second part
  exact ⟨first, second, part⟩

/-- Apply `wireSlice` and discharge the nonnegative bounds and endpoint. -/
macro "wire_slice " bytes:term ", " start:term ", " width:term : term =>
  `(wireSlice $bytes $start $width (by omega) (by omega) (by first | omega | (simp <;> omega)))

theorem indexedEntry_fits {offset width count index size : Int}
    (widthNonnegative : 0 ≤ width) (inRange : index < count)
    (groupFits : offset + width * count ≤ size) :
    offset + width * index + width ≤ size := by
  have scaled := Int.mul_le_mul_of_nonneg_left (show index + 1 ≤ count by omega) widthNonnegative
  rw [Int.mul_add, Int.mul_one] at scaled
  omega

open Lynx.Term.Bitstring in
theorem matchTail_wireBytes (bytes : List UInt8) :
    matchTail (wireBytes bytes) (.atom "all") 8 = true := by
  simp [wireBytes, matchTail, bitSize]
  split <;> omega

open Lynx.Term.Bitstring in
theorem matchBitTail_wireBytes (bytes : List UInt8) :
    matchTail (wireBytes bytes) (.atom "all") 1 = true := by
  simp [wireBytes, matchTail, Nat.mod_one]

/-- Reindex a bounded dispatcher law so its depth starts with a fixed number of successors. -/
theorem at_depth (minimum : Nat) {result : Nat → Prop}
    (checked : ∀ extra, result (extra + minimum)) :
    ∃ bound, ∀ depth, bound ≤ depth → result depth := by
  refine ⟨minimum, fun depth enough => ?_⟩
  obtain ⟨extra, rfl⟩ : ∃ extra, depth = extra + minimum := ⟨depth - minimum, by omega⟩
  exact checked extra

/-- The bytes a fixed character array keeps: everything before the first NUL. -/
def beforeNul (bytes : List UInt8) : List UInt8 :=
  bytes.takeWhile (· != 0)

theorem beforeNul_length_le (bytes : List UInt8) : (beforeNul bytes).length ≤ bytes.length :=
  (List.takeWhile_sublist _).length_le

theorem beforeNul_cases (bytes : List UInt8) :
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

theorem take_beforeNul (bytes : List UInt8) :
    bytes.take (beforeNul bytes).length = beforeNul bytes :=
  (List.prefix_iff_eq_take.mp (List.takeWhile_prefix _)).symm

theorem binaryPart_beforeNul (bytes : List UInt8) :
    Erlang.erlang.«binary_part/3» (wireBytes bytes) (.integer 0)
      (.integer (beforeNul bytes).length) = .ok (wireBytes (beforeNul bytes)) := by
  simpa only [Int.natCast_zero, List.drop_zero, take_beforeNul] using
    binaryPart_wireBytes bytes 0 (beforeNul bytes).length (by simpa using beforeNul_length_le bytes)

/-- The NUL trim GridCodec emits for fixed character arrays. -/
def nulPrefix (field : Lynx.Term) : Except Lynx.Exception Lynx.Term := do
  let found ← Erlang.binary.«match/2» field (wireBytes [0])
  match found with
  | .tuple ⟨[.integer 0, _]⟩ => pure (wireBytes [])
  | .tuple ⟨[position, _]⟩ => Erlang.erlang.«binary_part/3» field (.integer 0) position
  | .atom "nomatch" => pure field
  | result => .error (.error (.tuple #[.atom "case_clause", result]))

theorem nulPrefix_wire (bytes : List UInt8) :
    nulPrefix (wireBytes bytes) = .ok (wireBytes (beforeNul bytes)) := by
  rcases beforeNul_cases bytes with ⟨whole, absent⟩ | ⟨suffix, shape, absent⟩
  · have noMatch : Erlang.binary.«match/2» (wireBytes bytes) (wireBytes [0]) =
        .ok (.atom "nomatch") := Erlang.binary.match_absent 0 bytes absent
    simp [nulPrefix, noMatch, whole]
  · have first : Erlang.binary.«match/2» (wireBytes (beforeNul bytes ++ 0 :: suffix)) (wireBytes [0]) =
        .ok (.tuple #[.integer (beforeNul bytes).length, .integer 1]) :=
      Erlang.binary.match_first 0 (beforeNul bytes) suffix absent
    rw [← shape] at first
    unfold nulPrefix
    rw [first, Lynx.Except.ok_bind]
    cases length : (beforeNul bytes).length with
    | zero =>
      have empty : beforeNul bytes = [] := List.length_eq_zero_iff.mp length
      simp [empty]
    | succ n =>
      change Erlang.erlang.«binary_part/3» (wireBytes bytes) (.integer 0) (.integer (Int.ofNat (n + 1))) = _
      rw [Int.ofNat_eq_natCast]
      simpa only [length] using binaryPart_beforeNul bytes

/-- Copying a byte-aligned binary returns the same term. -/
theorem copy_wireBytes (bytes : List UInt8) :
    Erlang.binary.«copy/1» (wireBytes bytes) = .ok (wireBytes bytes) :=
  Erlang.binary.copy_binary bytes

/-! Maps, by their bindings. Erlang does not order a map's keys, so proofs
state what a map binds, never the order of its entries. -/

open Lynx in
/-- A map lookup tries the first binding, then the rest. -/
theorem lookup_cons (key value query : Term) (rest : List (Term × Term)) :
    Term.mapLookup ((key, value) :: rest) query =
      if Term.compareExact (Term.fuel query key) query key = .eq then some value
      else Term.mapLookup rest query := by
  unfold Term.mapLookup
  by_cases hit : Term.compareExact (Term.fuel query key) query key = .eq <;> simp [hit]

open Lynx in
theorem lookup_nil (query : Term) : Term.mapLookup [] query = none := rfl

open Lynx in
/-- Maps that bind every key to the same value are exactly equal, whatever order
their bindings are listed in. -/
theorem mapsExact (a b : List (Term × Term)) (same : ∀ q, Term.mapLookup a q = Term.mapLookup b q) :
    Term.compareExact (Term.fuel (.map a) (.map b)) (.map a) (.map b) = .eq := by
  apply Term.map_compareExact_eq_of_lookup
  intro q
  rw [same q]
  cases Term.mapLookup b q with
  | none => exact .none
  | some v => exact .some (Term.compareExact_self v)

open Lynx in
theorem exactMaps (a b : List (Term × Term)) (same : ∀ q, Term.mapLookup a q = Term.mapLookup b q) :
    Erlang.erlang.«=:=/2» (.map a) (.map b) = .ok Term.true := by
  simp [Erlang.erlang.«=:=/2», mapsExact a b same]

open Lynx in
/-- Matching keys of maps reads the same values from maps with the same bindings. -/
theorem keysOf (a b : List (Term × Term)) (same : ∀ q, Term.mapLookup a q = Term.mapLookup b q)
    (keys : List Term) : Term.getMapKeys keys (.map a) = Term.getMapKeys keys (.map b) := by
  have lookups : (fun key => (a.find? fun entry =>
        Term.equalExact (Term.fuel key entry.1) key entry.1).map Prod.snd) =
      (fun key => (b.find? fun entry =>
        Term.equalExact (Term.fuel key entry.1) key entry.1).map Prod.snd) := funext same
  simp only [Term.getMapKeys]
  rw [lookups]

/-- The header fields a decoded header binds. -/
def headerBindings (block template schema version : Int) : List (Lynx.Term × Lynx.Term) :=
  [(.atom "block_length", .integer block), (.atom "template_id", .integer template),
    (.atom "schema_id", .integer schema), (.atom "version", .integer version)]

/-- What an `ArgumentError` with the given message binds. -/
def argumentErrorBindings (message : Lynx.Term) : List (Lynx.Term × Lynx.Term) :=
  [(.atom "__struct__", .atom "Elixir.ArgumentError"), (.atom "__exception__", .atom "true"),
    (.atom "message", message)]

/-- Lookups in map literals with constant keys, by cases on the queried key. -/
macro "map_lookups" : tactic => `(tactic| (
  intro q
  simp only [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil,
    Lynx.Term.compareExact_eq_atom, Lynx.Term.compareExact_eq_integer]
  repeat' split
  all_goals first | (simp_all; done) | rfl | (simp_all; rfl)))

open Lynx in
/-- A decoded result whose map binds the same values. -/
theorem exactOk (a b : List (Term × Term)) (rest : Term)
    (same : ∀ q, Term.mapLookup a q = Term.mapLookup b q) :
    Erlang.erlang.«=:=/2» (.tuple #[.atom "ok", .map a, rest]) (.tuple #[.atom "ok", .map b, rest]) =
      .ok Term.true := by
  simp [Erlang.erlang.«=:=/2», Term.compareExact_tuple, List.compareLex, mapsExact a b same]

open Lynx.Term.Bitstring in
/-- An n-byte segment keeps exactly n bytes of built bits. -/
theorem segmentOfBits (n : Nat) (bits : List Bool) (size : bits.length = n * 8) :
    binarySegment (ofBits bits) (.integer n) 8 = .ok (ofBits bits) := by
  have whole : bits.take (n * 8) = bits := by rw [← size, List.take_length]
  have full : bits.length ≤ bitSize (pack bits) ⟨bits.length % 8, Nat.mod_lt _ (by decide)⟩ := by
    rw [pack_bitSize]; exact Nat.le_refl _
  conv => lhs; unfold ofBits
  simp only [binarySegment, pack_toBits]
  have fits : n * 8 ≤ bitSize (pack bits) ⟨bits.length % 8, Nat.mod_lt _ (by decide)⟩ := by
    rw [← size]; exact full
  simp [fits, whole]

/-- Enumerating an empty map gives no entries, as `cbv` leaves `mapEntries []`. -/
theorem enumeration_nil : (Lynx.Term.mapEnumeration []).val = [] := Lynx.Term.mapEntries_nil

/-- Enumerating a one-entry map gives that entry. -/
theorem enumeration_singleton (key value : Lynx.Term) :
    (Lynx.Term.mapEnumeration [(key, value)]).val = [(key, value)] :=
  Lynx.Term.mapEntries_singleton key value

end GridCodecProofs
