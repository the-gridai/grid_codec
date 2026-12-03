module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.UuidTextTest

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.UuidText

open Lynx
open Lynx.Term.Bitstring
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

end GridCodecProofs.UuidText
