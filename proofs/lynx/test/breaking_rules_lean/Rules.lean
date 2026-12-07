module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.BreakingRulesTest
public import Erlang.program

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.BreakingRules

open Lynx

/-- The decimal text of an integer, as `integer_to_binary/1` writes it. -/
def digits (n : Int) : ByteArray := ⟨(Lynx.Conversions.signedRadix 10 n).toArray⟩

/-- Interpolating an integer writes its decimal text. -/
theorem text (dispatcher : Dispatcher) (n : Int) :
    Elixir.String.Chars.«to_string/1» dispatcher (.integer n) =
      .ok (Term.Bitstring.ofBits (Term.Bitstring.toBits (digits n) 0)) := by
  rw [Term.Bitstring.ofBits_toBits_aligned]
  rfl

/-- A binary segment of a whole binary keeps it. -/
theorem segment (bytes : ByteArray) :
    Term.Bitstring.binarySegment (Term.Bitstring.ofBits (Term.Bitstring.toBits bytes 0)) (.atom "all") 8 =
      .ok (Term.Bitstring.ofBits (Term.Bitstring.toBits bytes 0)) := by
  rw [Term.Bitstring.ofBits_toBits_aligned]
  simp only [Term.Bitstring.binarySegment, Term.Bitstring.bitSize]
  split
  · split <;> simp
  · rename_i bounds
    exact absurd ⟨by decide, by decide⟩ bounds

/-- Binary construction binds each segment it builds. -/
theorem bind_ok {ε α β : Type} (x : α) (f : α → Except ε β) : (Except.ok x).bind f = f x := rfl

/-- Reversing a single issue keeps it. -/
theorem reverse_one (dispatcher : Dispatcher) (issue : Term) :
    Elixir.Enum.«reverse/1» dispatcher (.cons issue .nil) = .ok (.cons issue .nil) := rfl

/-- An integer differs from nil. -/
theorem integer_ne_nil (n : Int) :
    Erlang.erlang.«/=/2» (.integer n) (.atom "nil") = .ok (.atom "true") := by
  simp [Erlang.erlang.«/=/2»]

/-- The schema diff `header_diff/2` builds from two schemas, taken from its
translation so no proof restates the order of its entries. -/
def headerDiff (old new : Term) : Term :=
  match Elixir.GridCodec.Lynx.BreakingRulesTest.«header_diff/2» old new with
  | .ok diff => diff
  | _ => .nil

theorem header_diff (old new : Term) :
    Elixir.GridCodec.Lynx.BreakingRulesTest.«header_diff/2» old new = .ok (headerDiff old new) := rfl

namespace Wire
open Elixir.GridCodec.Breaking.Rules.Wire

/-- Struct rules only see removed and changed structs. -/
theorem structs (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_structs/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

/-- Enum rules only see changed enums. -/
theorem enums (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_enums/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

/-- Custom type rules only see changed types. -/
theorem types (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_custom_types/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

end Wire

namespace Source
open Elixir.GridCodec.Breaking.Rules.Source

/-! Rename, default and requirement rules only see added, removed and changed
declarations. -/

theorem structRenames (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_struct_renames/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

theorem fieldRenames (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_field_renames/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

theorem fieldDefaultChanges (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_field_default_changes/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

theorem fieldMadeRequired (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_field_made_required/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

theorem enumRenames (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_enum_renames/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

theorem enumValueRenames (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_enum_value_renames/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

theorem typeRenames (dispatcher : Dispatcher) (issues old new path : Term) :
    «check_type_renames/3» dispatcher issues (headerDiff old new) path = .ok issues := by
  cbv <;> simp only [Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv

end Source

/-- The operands of an `or`/`and` guard that admit only nil and integers. -/
theorem nilOrInteger (t : Term)
    (h : Except.orElse (Erlang.erlang.«==/2» t (.atom "nil")) (Erlang.erlang.«is_integer/1» t) =
      .ok Term.true) :
    t = .atom "nil" ∨ ∃ n, t = .integer n := by
  cases t <;> simp_all [Erlang.erlang.«==/2», Erlang.erlang.«is_integer/1», Term.true]

end GridCodecProofs.BreakingRules
