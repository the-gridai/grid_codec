module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.RefinedConstructorTest
public import Erlang.program

@[expose] public section

set_option maxRecDepth 8192
set_option maxHeartbeats 3000000

namespace GridCodecProofs.RefinedConstructors

open Lynx
open Elixir.GridCodec.Lynx
open Elixir.GridCodec.Lynx.RefinedConstructorTest
open Elixir.GridCodec.Lynx.ConstructedRefinedOctet

def dispatch (extra : Nat) := Lynx.Dispatcher.ofTable Erlang.program.fun_table (extra + 16)
def attrs (value : Term) : Term := .map [(.atom "value", value)]
/-- The record the update law starts from, as the law's `existing/1` helper
builds it. -/
def record (cache : Term) : Term :=
  match «existing/1» cache with
  | .ok existing => existing
  | _ => .nil

/-! The maps the constructors build, each taken from the translated code that
builds it, so no proof restates the order of their entries. -/

def constructed (value : Term) : Term :=
  match (do
    let seed ← «__struct__/0»
    Elixir.Kernel.«struct/2» (dispatch 0) seed (attrs value)) with
  | .ok struct => struct
  | _ => .nil

def updated (cache value : Term) : Term :=
  match Elixir.Kernel.«struct/2» (dispatch 0) (record cache) (attrs value) with
  | .ok struct => struct
  | _ => .nil

def base (cache : Term) : Term :=
  match Elixir.Map.«from_struct/1» (dispatch 0) (record cache) with
  | .ok fields => fields
  | _ => .nil

def merged (cache value : Term) : Term :=
  match Erlang.maps.«merge/2» (base cache) (attrs value) with
  | .ok fields => fields
  | _ => .nil

/-- What a constructed record binds. -/
def structBindings (value cache : Term) : List (Term × Term) :=
  [(.atom "__struct__", .atom "Elixir.GridCodec.Lynx.ConstructedRefinedOctet"),
    (.atom "value", value), (.atom "cache", cache)]

/-- What the fields merged for an update bind. -/
def mergedBindings (value cache : Term) : List (Term × Term) :=
  [(.atom "value", value), (.atom "cache", cache)]

local macro "evaluate" : tactic => `(tactic| first
  | (cbv; done)
  | (cbv <;> simp only [Lynx.Term.mapEntries_singleton, GridCodecProofs.enumeration_singleton] <;> cbv)
  | cbv)

def word (value : Term) : Term := Term.list [.tuple #[.atom "value", value]]
def stringAttrs (value : Term) : Term := .map [(wireBytes "value".toUTF8.data.toList, value)]

private theorem existingRecord (cache : Term) : «existing/1» cache = .ok (record cache) := rfl

private theorem structUpdates (extra : Nat) (cache value : Term) :
    Elixir.Kernel.«struct/2» (dispatch extra) (record cache) (attrs value) =
      .ok (updated cache value) := by
  evaluate

private theorem structDefault (extra : Nat) (value : Term) :
    (do
      let seed ← «__struct__/0»
      Elixir.Kernel.«struct/2» (dispatch extra) seed (attrs value)) = .ok (constructed value) := by
  evaluate

private theorem fromStruct (extra : Nat) (cache : Term) :
    Elixir.Map.«from_struct/1» (dispatch extra) (record cache) = .ok (base cache) := by
  evaluate

private theorem mergeStep (cache value : Term) :
    Erlang.maps.«merge/2» (base cache) (attrs value) = .ok (merged cache value) := by
  evaluate

private theorem constructedShape (value : Term) :
    ∃ entries, constructed value = .map entries ∧
      ∀ q, Term.mapLookup entries q = Term.mapLookup (structBindings value (.atom "cold")) q := by
  refine ⟨?entries, ?shape, ?fields⟩
  case shape =>
    evaluate <;> rfl
  case fields =>
    simp only [structBindings]
    map_lookups

private theorem updatedShape (cache value : Term) :
    ∃ entries, updated cache value = .map entries ∧
      ∀ q, Term.mapLookup entries q = Term.mapLookup (structBindings value cache) q := by
  refine ⟨?entries, ?shape, ?fields⟩
  case shape =>
    evaluate <;> rfl
  case fields =>
    simp only [structBindings]
    map_lookups

private theorem mergedShape (cache value : Term) :
    ∃ entries, merged cache value = .map entries ∧
      ∀ q, Term.mapLookup entries q = Term.mapLookup (mergedBindings value cache) q := by
  refine ⟨?entries, ?shape, ?fields⟩
  case shape =>
    evaluate <;> rfl
  case fields =>
    simp only [mergedBindings]
    map_lookups

private theorem normalized (extra : Nat) (value : Term) :
    «__normalize_keys__/1» (dispatch extra) (attrs value) = .ok (attrs value) := by
  cbv <;> simp only [Lynx.Term.mapEntries_singleton, GridCodecProofs.enumeration_singleton] <;> cbv

private theorem normalizedString (extra : Nat) (value : Term) :
    «__normalize_keys__/1» (dispatch extra) (stringAttrs value) = .ok (attrs value) := by
  cbv <;> simp only [Lynx.Term.mapEntries_singleton, GridCodecProofs.enumeration_singleton] <;> cbv

private theorem keywordAttrs (extra : Nat) (value : Term) :
    Elixir.Map.«new/1» (dispatch extra) (word value) = .ok (attrs value) := by
  cbv

def ok (value : Term) : Term := .tuple #[.atom "ok", value]
/-- The cast error `__cast__/1` returns, built by `ValidationError.cast_error/5`. -/
def castError (value : Term) : Term :=
  .tuple #[.atom "error",
    match Elixir.GridCodec.ValidationError.«cast_error/5»
        (.atom "Elixir.GridCodec.Lynx.ConstructedRefinedOctet") (.atom "value")
        (.atom "Elixir.GridCodec.Lynx.LowOctet") value
        (wireBytes "must be below 128".toUTF8.data.toList) with
    | .ok error => error
    | _ => .nil]

def legal (value : Term) : Prop :=
  value = .atom "nil" ∨ ∃ n : Int, value = .integer n ∧ 0 ≤ n ∧ n ≤ 255

def rejects : Term → Bool
  | .integer n => decide (128 ≤ n)
  | _ => false

private theorem legalInput (value : Term)
    (domain : «refined_new_checks_octets_and_initializes_the_virtual_default:requires/1» value =
      .ok Term.true) : legal value := by
  simp only [«refined_new_checks_octets_and_initializes_the_virtual_default:requires/1»,
    Term.true, Lynx.Except.orElse_eq_true, Lynx.Except.andAlso_eq_true] at domain
  rcases domain with nil | ⟨notNil, ⟨integral, lower⟩, upper⟩
  · exact Or.inl (by simpa [Erlang.erlang.«==/2», Term.equal_eq_decide, Term.true, Term.false] using nil)
  · cases value <;> simp [Erlang.erlang.«is_integer/1», Term.false] at integral
    rename_i n
    have lo : 0 ≤ n := by simpa [Term.true, Term.false] using lower
    have hi : n ≤ 255 := by simpa [Term.true, Term.false] using upper
    exact Or.inr ⟨n, rfl, lo, hi⟩

def fieldText : Term := .bitstring ⟨#[118, 97, 108, 117, 101]⟩ 0 (Term.Bitstring.valid_aligned _)

private theorem castFields (entries : List (Term × Term)) (value : Term)
    (found : Erlang.maps.«find/2» (.atom "value") (.map entries) = .ok (ok value) ∨
      (Erlang.maps.«find/2» (.atom "value") (.map entries) = .ok (.atom "error") ∧
        Elixir.Map.«get/2» (.map entries) fieldText = .ok value))
    (valid : legal value) :
    «__cast__/1» (.map entries) =
      if rejects value then .ok (castError value) else .ok (ok (attrs value)) := by
  unfold «__cast__/1»
  simp only []
  rw [show Elixir.Map.«get/2» (.map entries)
    (.bitstring ⟨#[118, 97, 108, 117, 101]⟩ 0 (Term.Bitstring.valid_aligned _)) =
      Elixir.Map.«get/2» (.map entries) fieldText from rfl]
  rcases found with found | ⟨missing, atString⟩ <;>
    first
    | simp only [found, ok, Lynx.Except.ok_bind]
    | simp only [missing, atString, Lynx.Except.ok_bind]
  all_goals
    rcases valid with rfl | ⟨n, rfl, lo, hi⟩
    · simp [ok, attrs, rejects]
    · by_cases pass : n < 128
      all_goals
        have limit : 128 ≤ n ↔ ¬n < 128 := by omega
        simp [ok, attrs, castError, rejects, limit, LowOctet.«refine/1»,
          Elixir.GridCodec.ValidationError.«cast_error/5», Lynx.Except.tryWith,
          Lynx.Exception.classTerm, Lynx.Exception.reason, Term.getMapKeys,
          Erlang.erlang.«is_integer/1», lo, hi, pass, Term.true, Term.false]
      all_goals rfl

private theorem validRecord (entries : List (Term × Term)) (value : Term)
    (field : Term.getMapKeys [.atom "value"] (.map entries) = [value])
    (valid : legal value) (accepted : rejects value = false) :
    «__validate__/1» (.map entries) = .ok (.atom "ok") := by
  rcases valid with rfl | ⟨n, rfl, lo, hi⟩
  · simp [«__validate__/1», «__collect_type_validation_errors__/1»,
      «__collect_validator_errors__/1», «__validation_error_result__/1», field]
  · have pass : n < 128 := by
      simp [rejects] at accepted
      omega
    simp [«__validate__/1», «__collect_type_validation_errors__/1»,
      «__collect_validator_errors__/1», «__validation_error_result__/1», field,
      LowOctet.«refine/1», Erlang.erlang.«is_integer/1», lo, hi, pass, Term.true]

private theorem newMap (extra : Nat) (entries : List (Term × Term)) (value : Term)
    (cast : «__cast__/1» (.map entries) =
      if rejects value then .ok (castError value) else .ok (ok (attrs value)))
    (valid : legal value) :
    «new/1» (dispatch (extra + 1)) (.map entries) =
      if rejects value then .ok (castError value) else .ok (ok (constructed value)) := by
  rw [«new/1».eq_def]
  have notList : Erlang.erlang.«is_list/1» (.map entries) = .ok (.atom "false") := rfl
  simp only [notList, Lynx.Except.guard_ok]
  change (do
    let result ← «__cast__/1» (.map entries)
    match result with
    | .tuple ⟨[.atom "ok", coerced]⟩ => do
      let seed ← «__struct__/0»
      let struct ← Elixir.Kernel.«struct/2» (dispatch extra) seed coerced
      let validation ← «__validate__/1» struct
      match validation with
      | .atom "ok" => pure (ok struct)
      | err@(.tuple ⟨[.atom "error", _]⟩) => pure err
      | other => Except.error (.error (.tuple #[.atom "case_clause", other]))
    | err@(.tuple ⟨[.atom "error", _]⟩) => pure err
    | other => Except.error (.error (.tuple #[.atom "case_clause", other]))) = _
  rw [cast]
  cases rejected : rejects value
  · obtain ⟨fields, shape, bound⟩ := constructedShape value
    have checked : «__validate__/1» (constructed value) = .ok (.atom "ok") := by
      rw [shape]
      exact validRecord _ value (by rw [GridCodecProofs.keysOf _ _ bound]; rfl) valid rejected
    simp only [Bool.false_eq_true, ite_false, Lynx.Except.ok_bind, ok]
    change (do
      let struct ← (do let seed ← «__struct__/0»; Elixir.Kernel.«struct/2» (dispatch extra) seed (attrs value))
      let validation ← «__validate__/1» struct
      match validation with
      | .atom "ok" => pure (ok struct)
      | err@(.tuple ⟨[.atom "error", _]⟩) => pure err
      | other => Except.error (.error (.tuple #[.atom "case_clause", other]))) = _
    rw [structDefault, Lynx.Except.ok_bind, checked]
    rfl
  · rfl

private theorem newKeyword (extra : Nat) (value : Term) :
    «new/1» (dispatch (extra + 2)) (word value) = «new/1» (dispatch (extra + 1)) (attrs value) := by
  conv => lhs; rw [«new/1».eq_def]
  change (do
    let fields ← Elixir.Map.«new/1» (dispatch (extra + 1)) (word value)
    «new/1» (dispatch (extra + 1)) fields) = _
  rw [keywordAttrs, Lynx.Except.ok_bind]

private theorem updatedMap (extra : Nat) (entries : List (Term × Term)) (value cache : Term)
    (valid : legal value)
    (keys : «__normalize_keys__/1» (dispatch extra) (.map entries) = .ok (attrs value)) :
    «update/2» (dispatch (extra + 1)) (record cache) (.map entries) =
      if rejects value then .ok (castError value) else .ok (ok (updated cache value)) := by
  have cast : «__cast__/1» (merged cache value) =
      if rejects value then .ok (castError value) else .ok (ok (attrs value)) := by
    obtain ⟨fields, shape, bound⟩ := mergedShape cache value
    rw [shape]
    apply castFields _ value (.inl _) valid
    simp [Erlang.maps.«find/2», bound, mergedBindings, GridCodecProofs.lookup_cons,
      GridCodecProofs.lookup_nil, Term.compareExact_eq_atom, ok]
  rw [«update/2».eq_def]
  have notList : Erlang.erlang.«is_list/1» (.map entries) = .ok (.atom "false") := rfl
  have kind : Term.getMapKeys [.atom "__struct__"] (record cache) =
      [.atom "Elixir.GridCodec.Lynx.ConstructedRefinedOctet"] := rfl
  simp only [kind, notList, Lynx.Except.guard_ok]
  change (do
    let base ← Elixir.Map.«from_struct/1» (dispatch extra) (record cache)
    let keys ← «__normalize_keys__/1» (dispatch extra) (.map entries)
    let merged ← Erlang.maps.«merge/2» base keys
    let result ← «__cast__/1» merged
    match result with
    | .tuple ⟨[.atom "ok", coerced]⟩ => do
      let struct ← Elixir.Kernel.«struct/2» (dispatch extra) (record cache) coerced
      let validation ← «__validate__/1» struct
      match validation with
      | .atom "ok" => pure (ok struct)
      | err@(.tuple ⟨[.atom "error", _]⟩) => pure err
      | other => Except.error (.error (.tuple #[.atom "case_clause", other]))
    | err@(.tuple ⟨[.atom "error", _]⟩) => pure err
    | other => Except.error (.error (.tuple #[.atom "case_clause", other]))) = _
  rw [fromStruct, Lynx.Except.ok_bind, keys, Lynx.Except.ok_bind, mergeStep, Lynx.Except.ok_bind, cast]
  cases rejected : rejects value
  · obtain ⟨fields, shape, bound⟩ := updatedShape cache value
    have checked : «__validate__/1» (updated cache value) = .ok (.atom "ok") := by
      rw [shape]
      exact validRecord _ value (by rw [GridCodecProofs.keysOf _ _ bound]; rfl) valid rejected
    simp only [Bool.false_eq_true, ite_false, Lynx.Except.ok_bind, ok]
    rw [structUpdates, Lynx.Except.ok_bind, checked]
    rfl
  · rfl

private theorem updateKeyword (extra : Nat) (value cache : Term) :
    «update/2» (dispatch (extra + 2)) (record cache) (word value) =
    «update/2» (dispatch (extra + 1)) (record cache) (attrs value) := by
  conv => lhs; rw [«update/2».eq_def]
  change (do
    let fields ← Elixir.Map.«new/1» (dispatch (extra + 1)) (word value)
    «update/2» (dispatch (extra + 1)) (record cache) fields) = _
  rw [keywordAttrs, Lynx.Except.ok_bind]

def acceptedObservation (value cache : Term) : Term := .tuple #[.atom "ok", value, cache]
def rejectedObservation (value : Term) : Term :=
  .tuple #[.atom "cast_error", .atom "Elixir.GridCodec.Lynx.ConstructedRefinedOctet",
    .atom "value", .atom "Elixir.GridCodec.Lynx.LowOctet", value,
    wireBytes "must be below 128".toUTF8.data.toList]

private theorem referenceResult (value cache : Term) (valid : legal value) :
    «reference/2» value cache =
      .ok (if rejects value then rejectedObservation value else acceptedObservation value cache) := by
  rcases valid with rfl | ⟨n, rfl, _, _⟩
  · rfl
  · by_cases reject : 128 ≤ n <;>
      simp [«reference/2», Erlang.erlang.«is_integer/1», reject, rejects, Term.true, Term.false,
        rejectedObservation, acceptedObservation]
    all_goals rfl

private theorem seeStruct (value cache : Term) (entries : List (Term × Term))
    (bound : ∀ q, Term.mapLookup entries q = Term.mapLookup (structBindings value cache) q) :
    «observed/1» (ok (.map entries)) = .ok (acceptedObservation value cache) := by
  have keys := GridCodecProofs.keysOf _ _ bound
  simp only [ok, «observed/1», ↓keys]
  rfl

private theorem seeNew (value : Term) :
    «observed/1» (ok (constructed value)) = .ok (acceptedObservation value (.atom "cold")) := by
  obtain ⟨fields, shape, bound⟩ := constructedShape value
  rw [shape]
  exact seeStruct _ _ _ bound

private theorem seeUpdated (value cache : Term) :
    «observed/1» (ok (updated cache value)) = .ok (acceptedObservation value cache) := by
  obtain ⟨fields, shape, bound⟩ := updatedShape cache value
  rw [shape]
  exact seeStruct _ _ _ bound

private theorem seeError (value : Term) :
    «observed/1» (castError value) = .ok (rejectedObservation value) := by
  evaluate

private theorem atomCast (value : Term) (valid : legal value) :
    «__cast__/1» (attrs value) =
      if rejects value then .ok (castError value) else .ok (ok (attrs value)) :=
  castFields _ value (.inl rfl) valid

private theorem stringCast (value : Term) (valid : legal value) :
    «__cast__/1» (stringAttrs value) =
      if rejects value then .ok (castError value) else .ok (ok (attrs value)) :=
  castFields _ value (.inr ⟨rfl, rfl⟩) valid

theorem new_law (value : Term)
    (input : «refined_new_checks_octets_and_initializes_the_virtual_default:requires/1» value = .ok Term.true) :
    ∃ bound, ∀ depth, bound ≤ depth →
      Lynx.apply «refined_new_checks_octets_and_initializes_the_virtual_default:ensures/1»
        Erlang.program.fun_table depth value = .ok Term.true := by
  apply at_depth 18
  intro extra
  simp only [Lynx.apply_eq]
  change «refined_new_checks_octets_and_initializes_the_virtual_default:ensures/1»
    (dispatch (extra + 2)) value = _
  have valid := legalInput value input
  have atom : «new/1» (dispatch (extra + 2)) (attrs value) =
      if rejects value then .ok (castError value) else .ok (ok (constructed value)) :=
    newMap (extra + 1) _ value (atomCast value valid) valid
  have string : «new/1» (dispatch (extra + 2)) (stringAttrs value) =
      if rejects value then .ok (castError value) else .ok (ok (constructed value)) :=
    newMap (extra + 1) _ value (stringCast value valid) valid
  have word : «new/1» (dispatch (extra + 2)) (word value) =
      if rejects value then .ok (castError value) else .ok (ok (constructed value)) := by
    rw [newKeyword]
    exact newMap extra _ value (atomCast value valid) valid
  simp only [«refined_new_checks_octets_and_initializes_the_virtual_default:ensures/1»]
  change (do
    let atomResult ← «new/1» (dispatch (extra + 2)) (attrs value)
    let atomObs ← «observed/1» atomResult
    let atomRef ← «reference/2» value (.atom "cold")
    Lynx.Except.andAlso
      (Lynx.Except.andAlso (Erlang.erlang.«=:=/2» atomObs atomRef) (do
        let result ← «new/1» (dispatch (extra + 2)) (stringAttrs value)
        let observed ← «observed/1» result
        let expected ← «reference/2» value (.atom "cold")
        Erlang.erlang.«=:=/2» observed expected))
      (do
        let result ← «new/1» (dispatch (extra + 2)) (GridCodecProofs.RefinedConstructors.word value)
        let observed ← «observed/1» result
        let expected ← «reference/2» value (.atom "cold")
        Erlang.erlang.«=:=/2» observed expected)) = _
  cases rejected : rejects value <;>
    simp only [atom, string, word, referenceResult _ _ valid, rejected, Bool.false_eq_true,
      ite_false, ite_true, Lynx.Except.ok_bind, seeNew, seeError, Erlang.erlang.«=:=/2_self»,
      Term.true, Lynx.Except.andAlso_eq_true, and_self]

theorem update_law (value cache : Term)
    (input : «refined_update_checks_octets_and_preserves_runtime_virtuals:requires/2» value cache = .ok Term.true) :
    ∃ bound, ∀ depth, bound ≤ depth →
      Lynx.apply «refined_update_checks_octets_and_preserves_runtime_virtuals:ensures/2»
        Erlang.program.fun_table depth value cache = .ok Term.true := by
  apply at_depth 18
  intro extra
  simp only [Lynx.apply_eq]
  change «refined_update_checks_octets_and_preserves_runtime_virtuals:ensures/2»
    (dispatch (extra + 2)) value cache = _
  have valid := legalInput value input
  have atom : «update/2» (dispatch (extra + 2)) (record cache) (attrs value) =
      if rejects value then .ok (castError value) else .ok (ok (updated cache value)) :=
    updatedMap (extra + 1) _ value cache valid (normalized (extra + 1) value)
  have text : «update/2» (dispatch (extra + 2)) (record cache) (stringAttrs value) =
      if rejects value then .ok (castError value) else .ok (ok (updated cache value)) :=
    updatedMap (extra + 1) _ value cache valid (normalizedString (extra + 1) value)
  have word : «update/2» (dispatch (extra + 2)) (record cache) (word value) =
      if rejects value then .ok (castError value) else .ok (ok (updated cache value)) := by
    rw [updateKeyword]
    exact updatedMap extra _ value cache valid (normalized extra value)
  simp only [«refined_update_checks_octets_and_preserves_runtime_virtuals:ensures/2», existingRecord,
    Lynx.Except.ok_bind]
  change (do
    let atomResult ← «update/2» (dispatch (extra + 2)) (record cache) (attrs value)
    let atomObs ← «observed/1» atomResult
    let atomRef ← «reference/2» value cache
    Lynx.Except.andAlso
      (Lynx.Except.andAlso (Erlang.erlang.«=:=/2» atomObs atomRef) (do
        let result ← «update/2» (dispatch (extra + 2)) (record cache) (stringAttrs value)
        let observed ← «observed/1» result
        let expected ← «reference/2» value cache
        Erlang.erlang.«=:=/2» observed expected)) (do
      let result ← «update/2» (dispatch (extra + 2)) (record cache)
        (GridCodecProofs.RefinedConstructors.word value)
      let observed ← «observed/1» result
      let expected ← «reference/2» value cache
      Erlang.erlang.«=:=/2» observed expected)) = _
  cases rejected : rejects value <;>
    simp only [atom, text, word, referenceResult _ _ valid, rejected, Bool.false_eq_true,
      ite_false, ite_true, Lynx.Except.ok_bind, seeUpdated, seeError, Erlang.erlang.«=:=/2_self»,
      Term.true, Lynx.Except.andAlso_eq_true, and_self]

end GridCodecProofs.RefinedConstructors
