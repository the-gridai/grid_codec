module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.UuidTextTest

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.UuidText

open Lynx
open Lynx.Term.Bitstring
open GridCodecProofs
open Elixir.GridCodec.Lynx.UuidTextTest

/-- A term accepted as a nibble is a natural number below 16. -/
theorem nibbleOf (t : Term) (h : «nibble?/1» t = .ok Term.true) :
    ∃ n : Nat, n < 16 ∧ t = .integer n := by
  cases t <;> simp [«nibble?/1», Erlang.erlang.«is_integer/1», Term.true, Term.false] at h
  rename_i value
  obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le h.1
  exact ⟨n, by omega, rfl⟩

/-- A 4-bit segment reads back its nibble. -/
theorem readNibble (n : Nat) (small : n < 16) (rest : List Bool) :
    matchInteger (ofBits (integerBits n 4 false ++ rest)) (.integer 4) 1 false false =
      some (.integer n, ofBits rest) := by
  have matched := matchInteger_prefix (integerBits n 4 false) rest
  rw [integerBits_length, decodeInteger_integerBits, Nat.mod_eq_of_lt (by omega)] at matched
  exact matched

/-- The last 4-bit segment reads back its nibble and leaves nothing. -/
theorem readLastNibble (n : Nat) (small : n < 16) :
    matchInteger (ofBits (integerBits n 4 false)) (.integer 4) 1 false false =
      some (.integer n, ofBits []) := by
  simpa using readNibble n small []

/-- A nibble builds a 4-bit segment. -/
theorem segment4 (n : Nat) :
    integerSegment (.integer n) (.integer 4) 1 false = .ok (ofBits (integerBits n 4 false)) := by
  simp [integerSegment]

/-- A character builds an 8-bit segment. -/
theorem segment8 (n : Int) :
    integerSegment (.integer n) (.integer 8) 1 false = .ok (ofBits (integerBits n 8 false)) := by
  simp [integerSegment]

theorem bind_ok {ε α β : Type} (x : α) (f : α → Except ε β) : (Except.ok x).bind f = f x := rfl

theorem endOfBits : matchEnd (ofBits []) = true := rfl

/-- Extracting a nibble continues with its value and the remaining bits. -/
theorem extractNibble {β : Type} (n : Nat) (small : n < 16) (rest : List Bool)
    (found : Term → Term → β) (missing : Unit → β) :
    extract (matchInteger (ofBits (integerBits n 4 false ++ rest)) (.integer 4) 1 false false)
      found missing = found (.integer n) (ofBits rest) := by
  rw [readNibble n small rest, extract_some]

/-- Extracting the last nibble continues with its value and no bits. -/
theorem extractLastNibble {β : Type} (n : Nat) (small : n < 16)
    (found : Term → Term → β) (missing : Unit → β) :
    extract (matchInteger (ofBits (integerBits n 4 false)) (.integer 4) 1 false false)
      found missing = found (.integer n) (ofBits []) := by
  rw [readLastNibble n small, extract_some]

/-- The lowercase hexadecimal character code of a nibble. -/
def hexDigit (n : Nat) : Int := if (n : Int) < 10 then n + 48 else n + 97 - 10

/-- The formatter's inline `hex/1` writes a nibble's lowercase digit. -/
theorem hexBlock (n : Nat) :
    Lynx.Except.guard (Erlang.erlang.«</2» (.integer n) (.integer 10))
        (fun _ => Erlang.erlang.«+/2» (.integer n) (.integer 48))
        (fun _ => do
          let sum ← Erlang.erlang.«+/2» (.integer n) (.integer 97)
          Erlang.erlang.«-/2» sum (.integer 10)) =
      .ok (.integer (hexDigit n)) := by
  unfold hexDigit
  by_cases h : (n : Int) < 10 <;>
    simp [h]

/-- The reference `digit/1` agrees with the formatter. -/
theorem digitEq (n : Nat) : «digit/1» (.integer n) = .ok (.integer (hexDigit n)) := by
  unfold hexDigit
  by_cases h : (n : Int) < 10 <;>
    simp [«digit/1», h] <;> omega

/-! ## Getters -/

theorem completeField (input offset : Term)
    (valid : «complete_field?/2» input offset = .ok Term.true) :
    ∃ (bytes : List UInt8) (index : Nat),
      input = wireBytes bytes ∧ offset = .integer index ∧ index + 16 ≤ bytes.length := by
  cases input <;> simp [«complete_field?/2», Erlang.erlang.«is_binary/1»] at valid
  rename_i storage last proof
  have aligned : last = 0 := by
    by_cases same : last = 0
    · exact same
    · simp [same] at valid
  subst last
  cases offset <;> simp [Erlang.erlang.«is_integer/1»] at valid
  rename_i index
  rcases storage with ⟨⟨bytes⟩⟩
  have bounds : 0 ≤ index ∧ index + 16 ≤ (bytes.length : Int) := by
    by_cases start : 0 ≤ index <;>
      simp [start, Erlang.erlang.«byte_size/1», ByteArray.size] at valid ⊢ <;>
      exact valid
  obtain ⟨index, rfl⟩ := Int.eq_ofNat_of_zero_le bounds.1
  exact ⟨bytes, index, rfl, rfl, by omega⟩

theorem rawGet (bytes : List UInt8) (index : Nat) (fits : index + 16 ≤ bytes.length) :
    «raw_get/2» (wireBytes bytes) (.integer index) =
      «raw_reference/2» (wireBytes bytes) (.integer index) := by
  have skipped := matchBinary_wireBytes bytes index (by omega)
  have selected := matchBinary_wireBytes (bytes.drop index) 16 (by simp; omega)
  have part := binaryPart_wireBytes bytes index 16 fits
  simp only [Int.cast_ofNat_Int] at selected part
  simp only [«raw_get/2», «raw_reference/2», skipped, selected, part, extract_some,
    matchTail_wireBytes, Lynx.Except.ok_bind]

theorem rawValue (bytes : List UInt8) (index : Nat) (endian : Term)
    (fits : index + 16 ≤ bytes.length) :
    Elixir.GridCodec.Types.UUID.«get_value/3» (wireBytes bytes) (.integer index) endian =
      «raw_reference/2» (wireBytes bytes) (.integer index) := by
  have skipped := matchBinary_wireBytes bytes index (by omega)
  have selected := matchBinary_wireBytes (bytes.drop index) 16 (by simp; omega)
  have part := binaryPart_wireBytes bytes index 16 fits
  simp only [Int.cast_ofNat_Int] at selected part
  have tail := matchTail_wireBytes ((bytes.drop index).drop 16)
  dsimp only [wireBytes] at skipped selected part tail ⊢
  simp only [Elixir.GridCodec.Types.UUID.«get_value/3», «raw_reference/2», skipped, selected,
    part, extract_some, tail, Lynx.Except.ok_bind]
  rfl

/-- Erlang equality always answers with a boolean. -/
theorem equalBool (a b : Term) :
    ∃ p : Bool, Erlang.erlang.«==/2» a b = .ok (if p then Term.true else Term.false) :=
  ⟨_, rfl⟩

theorem rawReference (bytes : List UInt8) (index : Nat) (fits : index + 16 ≤ bytes.length) :
    ∃ value, «raw_reference/2» (wireBytes bytes) (.integer index) = .ok value := by
  have part := binaryPart_wireBytes bytes index 16 fits
  simp only [Int.cast_ofNat_Int] at part
  obtain ⟨p, equal⟩ := equalBool (wireBytes ((bytes.drop index).take 16))
    (.bitstring ⟨#[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩ 0 (valid_aligned _))
  simp only [«raw_reference/2», part, Lynx.Except.ok_bind, equal]
  cases p <;> simp [Term.true, Term.false]

theorem textGet (bytes : List UInt8) (index : Nat) (fits : index + 16 ≤ bytes.length) :
    «text_get/2» (wireBytes bytes) (.integer index) =
      «text_reference/2» (wireBytes bytes) (.integer index) := by
  have skipped := matchBinary_wireBytes bytes index (by omega)
  have selected := matchBinary_wireBytes (bytes.drop index) 16 (by simp; omega)
  have part := binaryPart_wireBytes bytes index 16 fits
  simp only [Int.cast_ofNat_Int] at selected part
  obtain ⟨p, equal⟩ := equalBool (wireBytes ((bytes.drop index).take 16))
    (.bitstring ⟨#[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩ 0 (valid_aligned _))
  simp only [«text_get/2», «text_reference/2», «raw_reference/2», skipped, selected, part,
    extract_some, matchTail_wireBytes, Lynx.Except.ok_bind, equal]
  cases p <;> simp [Term.true, Term.false, wireBytes]

theorem textValue (bytes : List UInt8) (index : Nat) (endian : Term)
    (fits : index + 16 ≤ bytes.length) :
    Elixir.GridCodec.Types.UUIDString.«get_value/3» (wireBytes bytes) (.integer index) endian =
      «text_get/2» (wireBytes bytes) (.integer index) := by
  have skipped := matchBinary_wireBytes bytes index (by omega)
  have selected := matchBinary_wireBytes (bytes.drop index) 16 (by simp; omega)
  simp only [Int.cast_ofNat_Int] at selected
  have tail := matchTail_wireBytes ((bytes.drop index).drop 16)
  obtain ⟨p, equal⟩ := equalBool (wireBytes ((bytes.drop index).take 16))
    (.bitstring ⟨#[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩ 0 (valid_aligned _))
  simp only [«text_get/2», skipped, selected, extract_some, tail, Lynx.Except.ok_bind, equal]
  dsimp only [wireBytes] at skipped selected tail equal ⊢
  simp only [Elixir.GridCodec.Types.UUIDString.«get_value/3», skipped, selected, extract_some, tail,
    Lynx.Except.ok_bind, equal]
  cases p
  · simp only [Term.false]
    rfl
  · rfl

/-- A binary is the concatenation of its bytes' big-endian bits. -/
theorem bytesBits : ∀ bytes : List UInt8,
    wireBytes bytes = ofBits (bytes.flatMap fun b => integerBits b.toNat 8 false)
  | [] => rfl
  | b :: rest => by
    have single : (Term.bitstring ⟨#[b]⟩ 0 (valid_aligned _) : Term) =
        ofBits (integerBits b.toNat 8 false) := by
      have built := integerSegment_byte b
      have bits := integerSegment_bits (b.toNat : Int) 8
      simp only [Int.cast_ofNat_Int] at bits
      rw [bits] at built
      injection built with same
      exact same.symm
    have joined : append (ofBits (integerBits b.toNat 8 false)) (wireBytes rest) =
        .ok (wireBytes (b :: rest)) := by
      rw [← single]
      exact append_bytes [b] rest
    rw [bytesBits rest, append_bits] at joined
    injection joined with same
    rw [← same, List.flatMap_cons]

private theorem splitByteFin : ∀ n : Fin 256,
    integerBits (n.val : Int) 8 false =
      integerBits ((n.val / 16 : Nat) : Int) 4 false ++ integerBits ((n.val % 16 : Nat) : Int) 4 false := by
  decide +kernel

/-- A byte's bits are its high nibble followed by its low nibble. -/
theorem splitByte (b : UInt8) :
    integerBits (b.toNat : Int) 8 false =
      integerBits ((b.toNat / 16 : Nat) : Int) 4 false ++
        integerBits ((b.toNat % 16 : Nat) : Int) 4 false :=
  splitByteFin ⟨b.toNat, b.toNat_lt⟩

theorem extractHigh {β : Type} (b : UInt8) (rest : List Bool)
    (found : Term → Term → β) (missing : Unit → β) :
    extract (matchInteger (ofBits (integerBits ((b.toNat / 16 : Nat) : Int) 4 false ++ rest))
      (.integer 4) 1 false false) found missing =
      found (.integer ((b.toNat / 16 : Nat) : Int)) (ofBits rest) :=
  extractNibble _ (by have := b.toNat_lt; omega) rest found missing

theorem extractLow {β : Type} (b : UInt8) (rest : List Bool)
    (found : Term → Term → β) (missing : Unit → β) :
    extract (matchInteger (ofBits (integerBits ((b.toNat % 16 : Nat) : Int) 4 false ++ rest))
      (.integer 4) 1 false false) found missing =
      found (.integer ((b.toNat % 16 : Nat) : Int)) (ofBits rest) :=
  extractNibble _ (Nat.mod_lt _ (by omega)) rest found missing

theorem extractLastLow {β : Type} (b : UInt8)
    (found : Term → Term → β) (missing : Unit → β) :
    extract (matchInteger (ofBits (integerBits ((b.toNat % 16 : Nat) : Int) 4 false))
      (.integer 4) 1 false false) found missing =
      found (.integer ((b.toNat % 16 : Nat) : Int)) (ofBits []) :=
  extractLastNibble _ (Nat.mod_lt _ (by omega)) found missing

theorem sixteen {α : Type} : ∀ l : List α, l.length = 16 →
    ∃ b1 b2 b3 b4 b5 b6 b7 b8 b9 b10 b11 b12 b13 b14 b15 b16, l = [b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15, b16]
  | [b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15, b16], _ => ⟨b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15, b16, rfl⟩

/-- The formatter accepts every 16-byte field. -/
theorem formatTotal (field : List UInt8) (size : field.length = 16) :
    ∃ text, Elixir.GridCodec.Types.UUIDString.«format_uuid/1» (wireBytes field) = .ok text := by
  obtain ⟨b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15, b16, rfl⟩ := sixteen field size
  rw [bytesBits]
  simp only [List.flatMap_cons, List.flatMap_nil, List.append_nil]
  simp only [splitByte, List.append_assoc]
  simp only [Elixir.GridCodec.Types.UUIDString.«format_uuid/1», extractHigh b1, extractLow b1, extractHigh b2, extractLow b2, extractHigh b3, extractLow b3, extractHigh b4, extractLow b4, extractHigh b5, extractLow b5, extractHigh b6, extractLow b6, extractHigh b7, extractLow b7, extractHigh b8, extractLow b8, extractHigh b9, extractLow b9, extractHigh b10, extractLow b10, extractHigh b11, extractLow b11, extractHigh b12, extractLow b12, extractHigh b13, extractLow b13, extractHigh b14, extractLow b14, extractHigh b15, extractLow b15, extractHigh b16, extractLastLow b16,
    endOfBits]
  simp only [hexBlock, segment8, bind_ok, append_bits, Lynx.Except.ok_bind]
  exact ⟨_, rfl⟩

theorem textReference (bytes : List UInt8) (index : Nat) (fits : index + 16 ≤ bytes.length) :
    ∃ value, «text_reference/2» (wireBytes bytes) (.integer index) = .ok value := by
  have part := binaryPart_wireBytes bytes index 16 fits
  simp only [Int.cast_ofNat_Int] at part
  obtain ⟨p, equal⟩ := equalBool (wireBytes ((bytes.drop index).take 16))
    (.bitstring ⟨#[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩ 0 (valid_aligned _))
  obtain ⟨text, formatted⟩ := formatTotal ((bytes.drop index).take 16) (by simp; omega)
  simp only [«text_reference/2», «raw_reference/2», part, Lynx.Except.ok_bind, equal]
  cases p
  · simp only [Term.false, Bool.false_eq_true, ↓reduceIte, Lynx.Except.pure_eq_ok,
      Lynx.Except.ok_bind]
    dsimp only [wireBytes] at formatted ⊢
    exact ⟨text, formatted⟩
  · simp [Term.true]

/-- A hexadecimal digit's character code, in either case. -/
def IsHex (c : Nat) : Prop := (48 ≤ c ∧ c ≤ 57) ∨ (97 ≤ c ∧ c ≤ 102) ∨ (65 ≤ c ∧ c ≤ 70)

/-- The value of a hexadecimal digit's character code. -/
def unhexVal (c : Nat) : Nat := if c ≤ 57 then c - 48 else if c ≤ 70 then c - 55 else c - 87

theorem hexOf (t : Term) (h : «hex?/1» t = .ok Term.true) : ∃ c : Nat, t = .integer c ∧ IsHex c := by
  cases t <;> simp [«hex?/1», Erlang.erlang.«is_integer/1», Term.true, Term.false] at h
  rename_i value
  have bounds : (48 ≤ value ∧ value ≤ 57) ∨ (97 ≤ value ∧ value ≤ 102) ∨ (65 ≤ value ∧ value ≤ 70) := by
    by_cases a : 48 ≤ value <;> by_cases b : value ≤ 57 <;> by_cases c : 97 ≤ value <;>
      by_cases d : value ≤ 102 <;> by_cases e : 65 ≤ value <;> by_cases f : value ≤ 70 <;>
      simp [a, b, c, d, e, f] at h <;> omega
  obtain ⟨c, rfl⟩ := Int.eq_ofNat_of_zero_le (show 0 ≤ value by omega)
  exact ⟨c, rfl, by unfold IsHex; omega⟩

/-- An 8-bit segment reads back its byte. -/
theorem extractByte {β : Type} (c : Nat) (small : c < 256) (rest : List Bool)
    (found : Term → Term → β) (missing : Unit → β) :
    extract (matchInteger (ofBits (integerBits c 8 false ++ rest)) (.integer 8) 1 false false)
      found missing = found (.integer c) (ofBits rest) := by
  have matched := matchInteger_prefix (integerBits c 8 false) rest
  rw [integerBits_length, decodeInteger_integerBits, Nat.mod_eq_of_lt (by omega)] at matched
  simp only [Int.cast_ofNat_Int] at matched
  rw [matched, extract_some]

theorem extractLastByte {β : Type} (c : Nat) (small : c < 256)
    (found : Term → Term → β) (missing : Unit → β) :
    extract (matchInteger (ofBits (integerBits c 8 false)) (.integer 8) 1 false false)
      found missing = found (.integer c) (ofBits []) := by
  simpa using extractByte c small [] found missing

/-- A dash reads back as its character code. -/
theorem extractDash {β : Type} (rest : List Bool) (found : Term → Term → β) (missing : Unit → β) :
    extract (matchInteger (ofBits (integerBits 45 8 false ++ rest)) (.integer 8) 1 false false)
      found missing = found (.integer 45) (ofBits rest) :=
  extractByte 45 (by decide) rest found missing

/-- The parser's inline `unhex/1` reads a hexadecimal digit's value. -/
theorem unhexBlock (c : Nat) (hex : IsHex c) :
    Lynx.Except.guard
        (Lynx.Except.andAlso (Erlang.erlang.«>=/2» (.integer c) (.integer 48))
          (Erlang.erlang.«=</2» (.integer c) (.integer 57)))
        (fun _ => Erlang.erlang.«-/2» (.integer c) (.integer 48))
        (fun _ =>
          Lynx.Except.guard
            (Lynx.Except.andAlso (Erlang.erlang.«>=/2» (.integer c) (.integer 97))
              (Erlang.erlang.«=</2» (.integer c) (.integer 102)))
            (fun _ => do
              let low ← Erlang.erlang.«-/2» (.integer c) (.integer 97)
              Erlang.erlang.«+/2» low (.integer 10))
            (fun _ =>
              Lynx.Except.guard
                (Lynx.Except.andAlso (Erlang.erlang.«>=/2» (.integer c) (.integer 65))
                  (Erlang.erlang.«=</2» (.integer c) (.integer 70)))
                (fun _ => do
                  let upper ← Erlang.erlang.«-/2» (.integer c) (.integer 65)
                  Erlang.erlang.«+/2» upper (.integer 10))
                (fun _ => Except.error (Exception.error (Term.atom "function_clause"))))) =
      .ok (.integer (unhexVal c)) := by
  unfold IsHex at hex
  unfold unhexVal
  rcases hex with ⟨a, b⟩ | ⟨a, b⟩ | ⟨a, b⟩
  · have : c ≤ 57 := b
    simp [this, show (48 : Int) ≤ c by omega, show (c : Int) ≤ 57 by omega]
    omega
  · simp [show ¬ c ≤ 57 by omega, show ¬ c ≤ 70 by omega, show (48 : Int) ≤ c by omega,
      show ¬ (c : Int) ≤ 57 by omega, show (97 : Int) ≤ c by omega, show (c : Int) ≤ 102 by omega]
    omega
  · simp [show ¬ c ≤ 57 by omega, show c ≤ 70 by omega, show (48 : Int) ≤ c by omega,
      show ¬ (c : Int) ≤ 57 by omega, show ¬ (97 : Int) ≤ c by omega, show (65 : Int) ≤ c by omega,
      show (c : Int) ≤ 70 by omega]
    omega

theorem valueEq (c : Nat) (hex : IsHex c) : «value/1» (.integer c) = .ok (.integer (unhexVal c)) := by
  unfold IsHex at hex
  unfold unhexVal
  rcases hex with ⟨a, b⟩ | ⟨a, b⟩ | ⟨a, b⟩
  · simp [«value/1», b, show (48 : Int) ≤ c by omega, show (c : Int) ≤ 57 by omega]
    omega
  · simp [«value/1», show ¬ c ≤ 57 by omega, show ¬ c ≤ 70 by omega, show (48 : Int) ≤ c by omega,
      show ¬ (c : Int) ≤ 57 by omega, show (97 : Int) ≤ c by omega, show (c : Int) ≤ 102 by omega]
    omega
  · simp [«value/1», show ¬ c ≤ 57 by omega, show c ≤ 70 by omega, show (48 : Int) ≤ c by omega,
      show ¬ (c : Int) ≤ 57 by omega, show ¬ (97 : Int) ≤ c by omega]
    omega

/-- A sized binary segment keeps a binary of exactly that many bytes. -/
theorem segmentBytes (bytes : List UInt8) (n : Nat) (size : bytes.length = n) :
    binarySegment (wireBytes bytes) (.integer n) 8 = .ok (wireBytes bytes) := by
  subst size
  by_cases empty : bytes = []
  · subst empty
    rfl
  · have width := toBits_length_aligned ⟨bytes.toArray⟩
    have nonzero : bytes.length ≠ 0 := by simpa using empty
    simp only [ByteArray.size, List.size_toArray] at width
    simp [binarySegment, wireBytes, bitSize, ByteArray.size, nonzero]
    rw [← width, List.take_length, ofBits_toBits_aligned]

theorem idKey (value : Term) :
    Term.getMapKeys [.atom "id"] (.map [(.atom "id", value)]) = [value] := by
  rfl

/-- A term accepted as an `n`-byte binary is a binary of `n` bytes. -/
theorem bytesOf (t : Term) (n : Nat)
    (h : Lynx.Except.andAlso (Erlang.erlang.«is_binary/1» t) (do
        let size ← Erlang.erlang.«byte_size/1» t
        Erlang.erlang.«==/2» size (.integer n)) = .ok Term.true) :
    ∃ bytes : List UInt8, bytes.length = n ∧ t = wireBytes bytes := by
  cases t <;> simp [Erlang.erlang.«is_binary/1»] at h
  rename_i storage last proof
  have aligned : last = 0 := by
    by_cases same : last = 0
    · exact same
    · simp [same] at h
  subst last
  rcases storage with ⟨⟨bytes⟩⟩
  simp [Erlang.erlang.«byte_size/1», ByteArray.size, Term.true] at h
  exact ⟨bytes, by omega, rfl⟩

theorem uuidOf (t : Term) (h : «uuid?/1» t = .ok Term.true) :
    ∃ bytes : List UInt8, bytes.length = 16 ∧ t = wireBytes bytes :=
  bytesOf t 16 h

theorem prefixedOf (t : Term) (h : «prefixed?/1» t = .ok Term.true) :
    ∃ bytes : List UInt8, bytes.length = 17 ∧ t = wireBytes bytes :=
  bytesOf t 17 h

theorem rawOrNil (t : Term) (h : «raw_or_nil?/1» t = .ok Term.true) :
    t = .atom "nil" ∨ ∃ bytes : List UInt8, bytes.length = 16 ∧ t = wireBytes bytes := by
  by_cases isNil : t = .atom "nil"
  · exact Or.inl isNil
  · right
    apply bytesOf t 16
    have notNil : Erlang.erlang.«==/2» t (.atom "nil") = .ok Term.false := by
      cases t <;> simp_all [Erlang.erlang.«==/2», Term.true, Term.false]
    simpa [«raw_or_nil?/1», notNil, Term.false] using h

/-- A binary never equals an atom. -/
theorem wireNotAtom (bytes : List UInt8) (name : String) : wireBytes bytes ≠ .atom name := by
  simp [wireBytes]

theorem wireEqualsAtom (bytes : List UInt8) (name : String) :
    Erlang.erlang.«==/2» (wireBytes bytes) (.atom name) = .ok Term.false := by
  simp [Erlang.erlang.«==/2», wireBytes, Term.false]

/-- A 16-byte binary fills a 16-byte segment. -/
theorem segment16 (bytes : List UInt8) (size : bytes.length = 16) :
    binarySegment (wireBytes bytes) (.integer 16) 8 = .ok (wireBytes bytes) :=
  segmentBytes bytes 16 size

/-- A sized tail pattern accepts a binary of exactly that many bytes. -/
theorem tailBytes (bytes : List UInt8) (n : Nat) (size : bytes.length = n) :
    matchTail (wireBytes bytes) (.integer n) 8 = true := by
  subst size
  by_cases empty : bytes = []
  · subst empty
    rfl
  · have nonzero : bytes.length ≠ 0 := by simpa using empty
    simp [matchTail, wireBytes, bitSize, ByteArray.size, nonzero]

theorem tail16 (bytes : List UInt8) (size : bytes.length = 16) :
    matchTail (wireBytes bytes) (.integer 16) 8 = true :=
  tailBytes bytes 16 size

/-- A sized tail pattern rejects a binary of another length. -/
theorem tailOther (bytes : List UInt8) (n : Nat) (size : bytes.length ≠ n) :
    matchTail (wireBytes bytes) (.integer n) 8 = false := by
  by_cases empty : bytes = []
  · subst empty
    simp at size
    have blank : ({ data := #[] } : ByteArray) = ByteArray.empty := rfl
    simp [matchTail, wireBytes, bitSize, blank]
    omega
  · have nonzero : bytes.length ≠ 0 := by simpa using empty
    simp [matchTail, wireBytes, bitSize, ByteArray.size, nonzero]
    omega

theorem ofBitsNotAtom (bits : List Bool) (name : String) : ofBits bits ≠ .atom name := by
  simp [ofBits]

/-- A sized tail pattern on built bits compares their length. -/
theorem tailOfBits (bits : List Bool) (n : Nat) :
    matchTail (ofBits bits) (.integer n) 8 = decide (bits.length = n * 8) := by
  simp [matchTail, ofBits, pack_bitSize]

theorem isBinaryOfBits (bits : List Bool) (aligned : bits.length % 8 = 0) :
    Erlang.erlang.«is_binary/1» (ofBits bits) = .ok Term.true := by
  have last : (⟨bits.length % 8, Nat.mod_lt _ (by decide)⟩ : Fin 8) = 0 := Fin.ext aligned
  simp only [ofBits, last]
  rfl

theorem byteSizeOfBits (bits : List Bool) :
    Erlang.erlang.«byte_size/1» (ofBits bits) = .ok (.integer ((bits.length + 7) / 8 : Nat)) := by
  simp [ofBits, Erlang.erlang.«byte_size/1»]

/-- The writer's clause for 36-byte (dashed) text rejects 32 bytes of text. -/
theorem skipDashed {α : Type} (bits : List Bool) (size : bits.length = 256)
    (body next : Unit → Except Lynx.Exception α) :
    Lynx.Except.guard
        (Lynx.Except.andAlso (Erlang.erlang.«is_binary/1» (ofBits bits)) do
          let n ← Erlang.erlang.«byte_size/1» (ofBits bits)
          Erlang.erlang.«==/2» n (.integer 36))
        body next = next () := by
  rw [isBinaryOfBits _ (by omega), byteSizeOfBits, size]
  rfl

/-- The writer's clause for 32-byte (undashed) text accepts 32 bytes of text. -/
theorem takeUndashed {α : Type} (bits : List Bool) (size : bits.length = 256)
    (body next : Unit → Except Lynx.Exception α) :
    Lynx.Except.guard
        (Lynx.Except.andAlso (Erlang.erlang.«is_binary/1» (ofBits bits)) do
          let n ← Erlang.erlang.«byte_size/1» (ofBits bits)
          Erlang.erlang.«==/2» n (.integer 32))
        body next = body () := by
  rw [isBinaryOfBits _ (by omega), byteSizeOfBits, size]
  rfl

theorem tail16OfBits (bits : List Bool) :
    matchTail (ofBits bits) (.integer 16) 8 = decide (bits.length = 128) :=
  tailOfBits bits 16

/-- A 16-byte segment keeps 128 built bits. -/
theorem segment16OfBits (bits : List Bool) (size : bits.length = 128) :
    binarySegment (ofBits bits) (.integer 16) 8 = .ok (ofBits bits) := by
  have whole : bits.take 128 = bits := by rw [← size, List.take_length]
  have full : bits.length ≤ bitSize (pack bits) ⟨bits.length % 8, Nat.mod_lt _ (by decide)⟩ := by
    rw [pack_bitSize]; exact Nat.le_refl _
  conv => lhs; unfold ofBits
  simp only [binarySegment, pack_toBits]
  have fits : 128 ≤ bitSize (pack bits) ⟨bits.length % 8, Nat.mod_lt _ (by decide)⟩ := by
    rw [← size]; exact full
  simp [fits, whole]

/-! ## PrefixedId fields -/

theorem completePrefixed (input offset : Term)
    (valid : «complete_prefixed?/2» input offset = .ok Term.true) :
    ∃ (bytes : List UInt8) (index : Nat),
      input = wireBytes bytes ∧ offset = .integer index ∧ index + 17 ≤ bytes.length := by
  cases input <;> simp [«complete_prefixed?/2», Erlang.erlang.«is_binary/1»] at valid
  rename_i storage last proof
  have aligned : last = 0 := by
    by_cases same : last = 0
    · exact same
    · simp [same] at valid
  subst last
  cases offset <;> simp [Erlang.erlang.«is_integer/1»] at valid
  rename_i index
  rcases storage with ⟨⟨bytes⟩⟩
  have bounds : 0 ≤ index ∧ index + 17 ≤ (bytes.length : Int) := by
    by_cases start : 0 ≤ index <;>
      simp [start, Erlang.erlang.«byte_size/1», ByteArray.size] at valid ⊢ <;>
      exact valid
  obtain ⟨index, rfl⟩ := Int.eq_ofNat_of_zero_le bounds.1
  exact ⟨bytes, index, rfl, rfl, by omega⟩

/-- The bytes from a field's offset start with its tag. -/
theorem dropCons (bytes : List UInt8) (index : Nat) (fits : index + 17 ≤ bytes.length) :
    ∃ b rest, bytes.drop index = b :: rest ∧ rest.length + index + 1 = bytes.length := by
  cases split : bytes.drop index with
  | nil =>
    have length := congrArg List.length split
    simp at length
    omega
  | cons b rest =>
    refine ⟨b, rest, rfl, ?_⟩
    have length := congrArg List.length split
    simp at length
    omega

theorem endWire : matchEnd (wireBytes []) = true := rfl

/-- The formatter writes whole bytes for every 16-byte field. -/
theorem formatBits (field : List UInt8) (size : field.length = 16) :
    ∃ bits : List Bool, bits.length % 8 = 0 ∧
      Elixir.GridCodec.Types.UUIDString.«format_uuid/1» (wireBytes field) = .ok (ofBits bits) := by
  obtain ⟨b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15, b16, rfl⟩ := sixteen field size
  rw [bytesBits]
  simp only [List.flatMap_cons, List.flatMap_nil, List.append_nil]
  simp only [splitByte, List.append_assoc]
  simp only [Elixir.GridCodec.Types.UUIDString.«format_uuid/1», extractHigh b1, extractLow b1, extractHigh b2, extractLow b2, extractHigh b3, extractLow b3, extractHigh b4, extractLow b4, extractHigh b5, extractLow b5, extractHigh b6, extractLow b6, extractHigh b7, extractLow b7, extractHigh b8, extractLow b8, extractHigh b9, extractLow b9, extractHigh b10, extractLow b10, extractHigh b11, extractLow b11, extractHigh b12, extractLow b12, extractHigh b13, extractLow b13, extractHigh b14, extractLow b14, extractHigh b15, extractLow b15, extractHigh b16, extractLastLow b16,
    endOfBits]
  simp only [hexBlock, segment8, bind_ok, append_bits, Lynx.Except.ok_bind]
  exact ⟨_, by simp [List.length_append, integerBits_length], rfl⟩

/-- The prefix `"user-"` builds a 40-bit segment. -/
theorem userPrefix :
    integerSegment (.integer 504447201837) (.integer 40) 1 false =
      .ok (ofBits (integerBits 504447201837 40 false)) := by
  simp [integerSegment]

/-- A whole-byte binary is kept by an `all` segment. -/
theorem segmentAll (bits : List Bool) (aligned : bits.length % 8 = 0) :
    binarySegment (ofBits bits) (.atom "all") 8 = .ok (ofBits bits) := by
  simp [binarySegment, ofBits, pack_bitSize] <;> simp [aligned]

theorem prefixedGet (bytes : List UInt8) (index : Nat) (fits : index + 17 ≤ bytes.length) :
    «prefixed_get/2» (wireBytes bytes) (.integer index) =
      «prefixed_reference/2» (wireBytes bytes) (.integer index) := by
  obtain ⟨b, rest, split, length⟩ := dropCons bytes index fits
  have skipped := matchBinary_wireBytes bytes index (by omega)
  rw [split] at skipped
  have tagged : matchInteger (wireBytes (b :: rest)) (.integer 8) 1 false false =
      some (.integer b.toNat, wireBytes rest) := matchInteger_byte b rest _
  have selected := matchBinary_wireBytes rest 16 (by omega)
  have one := binaryPart_wireBytes bytes index 1 (by omega)
  rw [split, show (b :: rest).take 1 = [b] from rfl] at one
  have single : matchInteger (wireBytes [b]) (.integer 8) 1 false false =
      some (.integer b.toNat, wireBytes []) := matchInteger_byte b [] _
  have dropped : bytes.drop (index + 1) = rest := by
    rw [← List.drop_drop, split]
    rfl
  have part := binaryPart_wireBytes bytes (index + 1) 16 (by omega)
  rw [dropped] at part
  have plus : Erlang.erlang.«+/2» (.integer index) (.integer 1) =
      .ok (.integer ((index + 1 : Nat) : Int)) := by
    simp
  simp only [Int.cast_ofNat_Int] at selected one part
  simp only [«prefixed_get/2», «prefixed_reference/2», skipped, tagged, selected, one, single, plus,
    part, extract_some, matchTail_wireBytes, endWire, Lynx.Except.ok_bind]

theorem prefixedReference (bytes : List UInt8) (index : Nat) (fits : index + 17 ≤ bytes.length) :
    ∃ value, «prefixed_reference/2» (wireBytes bytes) (.integer index) = .ok value := by
  obtain ⟨b, rest, split, length⟩ := dropCons bytes index fits
  have one := binaryPart_wireBytes bytes index 1 (by omega)
  rw [split, show (b :: rest).take 1 = [b] from rfl] at one
  have single : matchInteger (wireBytes [b]) (.integer 8) 1 false false =
      some (.integer b.toNat, wireBytes []) := matchInteger_byte b [] _
  have dropped : bytes.drop (index + 1) = rest := by
    rw [← List.drop_drop, split]
    rfl
  have part := binaryPart_wireBytes bytes (index + 1) 16 (by omega)
  rw [dropped] at part
  have plus : Erlang.erlang.«+/2» (.integer index) (.integer 1) =
      .ok (.integer ((index + 1 : Nat) : Int)) := by
    simp
  simp only [Int.cast_ofNat_Int] at one part
  obtain ⟨p, tagEq⟩ := equalBool (.integer b.toNat) (.integer 0)
  obtain ⟨q, uuidEq⟩ := equalBool (wireBytes (rest.take 16))
    (.bitstring ⟨#[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩ 0 (valid_aligned _))
  obtain ⟨bits, aligned, formatted⟩ := formatBits (rest.take 16) (by simp; omega)
  simp only [«prefixed_reference/2», one, single, plus, part, extract_some, endWire,
    Lynx.Except.ok_bind, tagEq]
  cases p <;> cases q <;>
    simp [Lynx.Except.andAlso, uuidEq, Term.true, Term.false, formatted, userPrefix,
      segmentAll bits aligned, bind_ok, append_bits]

/-- The text a PrefixedId field decodes to: `"user-"` followed by the formatted UUID. -/
def userText (uuid : Term) : Except Lynx.Exception Term := do
  let text ← Elixir.GridCodec.Types.UUIDString.«format_uuid/1» uuid
  Except.bind (integerSegment (.integer 504447201837) (.integer 40) 1 false)
    (fun lynxBinarySegment =>
      Except.bind (binarySegment text (.atom "all") 8)
        (fun lynxBinaryTail => append lynxBinarySegment lynxBinaryTail))

theorem userTextOk (field : List UInt8) (size : field.length = 16) :
    ∃ value, userText (wireBytes field) = .ok value := by
  obtain ⟨bits, aligned, formatted⟩ := formatBits field size
  simp [userText, formatted, userPrefix, segmentAll bits aligned, bind_ok, append_bits]

/-- Erlang equality on binaries compares their bytes. -/
theorem wireEq (a b : List UInt8) :
    Erlang.erlang.«==/2» (wireBytes a) (wireBytes b) =
      .ok (if a = b then Term.true else Term.false) := by
  have same := Term.binary_compare_eq ⟨a.toArray⟩ ⟨b.toArray⟩
  by_cases h : a = b <;> simp [Erlang.erlang.«==/2», wireBytes, same, h]

/-- Matching a whole binary as an unsigned integer reads its bytes big-endian. -/
theorem matchWhole (bytes : List UInt8) (width : Int) (exact : bytes.length * 8 = width) :
    matchInteger (wireBytes bytes) (.integer width) 1 false false =
      some (.integer ((bytes.foldl (fun value b => value * 256 + b.toNat) 0 : Nat) : Int),
        wireBytes []) := by
  have whole := matchInteger_bytes bytes [] (valid_aligned _) width (by simpa using exact)
  simp only [List.append_nil] at whole
  exact whole

/-- A big-endian reading is zero only when every byte is. -/
theorem foldZero : ∀ (bytes : List UInt8) (acc : Nat),
    bytes.foldl (fun value b => value * 256 + b.toNat) acc = 0 →
      acc = 0 ∧ ∀ b ∈ bytes, b.toNat = 0
  | [], _, h => ⟨h, by simp⟩
  | b :: bs, acc, h => by
    obtain ⟨first, rest⟩ := foldZero bs _ h
    have first' : acc * 256 + b.toNat = 0 := first
    refine ⟨by omega, ?_⟩
    intro x mem
    rcases List.mem_cons.mp mem with rfl | mem
    · omega
    · exact rest x mem

/-- A field that is not the null sentinel decodes to its prefixed text, whatever its tag. -/
theorem prefixedDecode (b : UInt8) (rest : List UInt8) (size : rest.length = 16)
    (live : b :: rest ≠ List.replicate 17 0) :
    «prefixed_decode/1» (wireBytes (b :: rest)) = userText (wireBytes rest) := by
  have whole := matchWhole (b :: rest) 136 (by simp [size])
  have nonzero : ((b :: rest).foldl (fun value b => value * 256 + b.toNat) 0 : Nat) ≠ 0 := by
    intro zero
    apply live
    obtain ⟨-, all⟩ := foldZero _ 0 zero
    refine List.eq_replicate_iff.mpr ⟨by simp [size], fun x mem => UInt8.toNat_inj.mp ?_⟩
    simpa using all x mem
  have tagged : matchInteger (wireBytes (b :: rest)) (.integer 8) 1 false false =
      some (.integer b.toNat, wireBytes rest) := matchInteger_byte b rest _
  have tail := tail16 rest size
  simp only [«prefixed_decode/1», whole, tagged, tail, extract_some]
  split
  · rename_i same
    simp only [Term.integer.injEq] at same
    exact absurd (by omega) nonzero
  · split <;> rfl

theorem byteOf (t : Term) (h : «byte?/1» t = .ok Term.true) : ∃ n : Int, t = .integer n := by
  cases t <;> simp [«byte?/1», Erlang.erlang.«is_integer/1», Term.true, Term.false] at h
  exact ⟨_, rfl⟩

/-- A sized binary pattern splits built bits at a byte boundary. -/
theorem matchBinaryOfBits (head rest : List Bool) (n : Nat) (width : head.length = n * 8) :
    matchBinary (ofBits (head ++ rest)) (.integer n) 8 = some (ofBits head, ofBits rest) := by
  conv => lhs; unfold ofBits
  simp only [matchBinary_eq_bitwise, pack_toBits]
  simp [← width]

/-- The writer skips the five bytes of `"user-"` (or whatever five bytes lead the text). -/
theorem dropPrefix5 (x1 x2 x3 x4 x5 : Int) (rest : List Bool) :
    matchBinary (ofBits (integerBits x1 8 false ++ (integerBits x2 8 false ++ (integerBits x3 8 false ++
        (integerBits x4 8 false ++ (integerBits x5 8 false ++ rest)))))) (.integer 5) 8 =
      some (ofBits (integerBits x1 8 false ++ (integerBits x2 8 false ++ (integerBits x3 8 false ++
        (integerBits x4 8 false ++ integerBits x5 8 false)))), ofBits rest) := by
  have split := matchBinaryOfBits (integerBits x1 8 false ++ (integerBits x2 8 false ++
    (integerBits x3 8 false ++ (integerBits x4 8 false ++ integerBits x5 8 false)))) rest 5
    (by simp [integerBits_length])
  simp only [List.append_assoc] at split
  exact split

theorem tail36OfBits (bits : List Bool) :
    matchTail (ofBits bits) (.integer 36) 8 = decide (bits.length = 288) :=
  tailOfBits bits 36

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

/-- A PrefixedId field is a 17-byte segment. -/
theorem segment17OfBits (bits : List Bool) (size : bits.length = 136) :
    binarySegment (ofBits bits) (.integer 17) 8 = .ok (ofBits bits) :=
  segmentOfBits 17 bits size

end GridCodecProofs.UuidText
