module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.LookupTest
public import Erlang.program

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.Lookup

open Lynx
open Elixir.GridCodec.Lynx.LookupTest

abbrev table := Erlang.program.fun_table

/-- The value `Map.get/2` returns for a key of a map: the stored value, or `nil`. -/
def field (entry key : Term) : Term :=
  match Term.getMapKeys [key] entry with
  | [value] => value
  | _ => .atom "nil"

def IsMap : Term → Prop
  | .map _ => True
  | _ => False

def AllMaps (entries : List Term) : Prop := ∀ entry ∈ entries, IsMap entry

theorem allMaps_cons {entry : Term} {entries : List Term} (maps : AllMaps (entry :: entries)) :
    IsMap entry ∧ AllMaps entries :=
  ⟨maps entry (by simp), fun other member => maps other (by simp [member])⟩

theorem get_map {entry : Term} (map : IsMap entry) (key : Term) :
    Elixir.Map.«get/2» entry key = .ok (field entry key) := by
  cases entry <;> simp only [IsMap] at map
  rename_i entries
  simp only [Elixir.Map.«get/2», Elixir.Map.«get/3», field]
  rcases found : Term.getMapKeys [key] (.map entries) with _ | ⟨value, _ | ⟨other, rest⟩⟩ <;> rfl

/-- Whether an entry passes the `side` equality filter. -/
def keep (side entry : Term) : Bool :=
  Term.equal (Term.fuel (field entry (.atom "side")) side) (field entry (.atom "side")) side

/-- A requires-level `maps?/1` describes a proper list of maps. -/
theorem maps_shape (entries : Term) (requires : «maps?/1» entries = .ok Term.true) :
    ∃ list, entries = Term.list list ∧ AllMaps list := by
  cases entries with
  | nil => exact ⟨[], rfl, by simp [AllMaps]⟩
  | cons entry rest =>
    cases entry <;> simp [«maps?/1», Erlang.erlang.«is_map/1», Term.true] at requires
    obtain ⟨list, rfl, maps⟩ := maps_shape rest requires
    refine ⟨_ :: list, rfl, ?_⟩
    intro other member
    simp only [List.mem_cons] at member
    rcases member with rfl | member
    · simp [IsMap]
    · exact maps other member
  | _ => simp [«maps?/1», Term.true] at requires

theorem kept_list (side : Term) : ∀ entries : List Term, AllMaps entries →
    «kept/2» (Term.list entries) side = .ok (Term.list (entries.filter (keep side)))
  | [], _ => rfl
  | entry :: entries, maps => by
    obtain ⟨head, rest⟩ := allMaps_cons maps
    simp only [«kept/2», get_map head, Lynx.Except.ok_bind, Erlang.erlang.«==/2»,
      kept_list side entries rest, List.filter_cons, keep]
    by_cases same :
        Term.equal (Term.fuel (field entry (.atom "side")) side) (field entry (.atom "side")) side = true
    · simp only [same, ↓reduceIte]; rfl
    · simp only [same]; rfl

def listingSpec (side : Term) : Term :=
  .map
    [(.atom "filters", Term.list [.tuple #[.atom "eq", .atom "side", side]]),
      (.atom "keys", .nil), (.atom "into", .atom "list"),
      (.atom "source", .tuple #[.atom "group", .atom "items"]),
      (.atom "name", .atom "by_side")]

abbrev listingStep (side : Term) : Term :=
  .function false "Elixir.GridCodec.Lookup" "-reduce_enum/2-fun-0-" 2 #[listingSpec side]

theorem passes_listing (depth : Nat) (side entry : Term) (map : IsMap entry) :
    Elixir.GridCodec.Lookup.«passes_filters?/2» (Dispatcher.ofTable table depth) entry
        (Term.list [.tuple #[.atom "eq", .atom "side", side]]) =
      .ok (if keep side entry then Term.true else Term.false) := by
  simp only [Elixir.GridCodec.Lookup.«passes_filters?/2», Elixir.Enum.«all?/2»,
    Elixir.Enum.«predicate_list/3», Lynx.Except.pure_eq_ok,
    Lynx.Except.ok_bind, Erlang.erlang.«is_list/1», Lynx.Except.guard_eq, Lynx.Except.tryWith_ok,
    Erlang.program.«Elixir.GridCodec.Lookup:-passes_filters?/2-fun-0-/1».pure,
    Elixir.GridCodec.Lookup.«-passes_filters?/2-fun-0-/2», get_map map, Erlang.erlang.«==/2», keep]
  by_cases same :
      Term.equal (Term.fuel (field entry (.atom "side")) side) (field entry (.atom "side")) side = true
  · simp only [same, ↓reduceIte]; rfl
  · simp only [same]; rfl

theorem listing_step (depth : Nat) (side entry acc : Term) (map : IsMap entry) :
    (Dispatcher.ofTable table (depth + 1)).pure (listingStep side)
        #[entry, .tuple #[.atom "ok", acc]] =
      .ok (.tuple #[.atom "cont",
        .tuple #[.atom "ok", if keep side entry then .cons entry acc else acc]]) := by
  cases entry <;> simp only [IsMap] at map
  rename_i pairs
  simp only [listingStep, Erlang.program.«Elixir.GridCodec.Lookup:-reduce_enum/2-fun-0-/2».pure,
    Elixir.GridCodec.Lookup.«-reduce_enum/2-fun-0-/3», Elixir.GridCodec.Lookup.«unwrap_entry/1»,
    Elixir.GridCodec.Lookup.«reduce_step/3», Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
  have filters : Term.getMapKeys [.atom "filters"] (listingSpec side) =
      [Term.list [.tuple #[.atom "eq", .atom "side", side]]] := rfl
  have into : Term.getMapKeys [.atom "into"] (listingSpec side) = [.atom "list"] := rfl
  simp only [filters, into, Lynx.Except.ok_bind, passes_listing depth side (.map pairs) trivial,
    Erlang.erlang.«==/2_self»]
  cases keep side (.map pairs) <;> rfl

def onto (entries : List Term) (acc : Term) : Term :=
  entries.foldl (fun acc entry => .cons entry acc) acc

theorem listing_reduce (depth : Nat) (side : Term) : ∀ (entries : List Term) (acc : Term),
    AllMaps entries →
    Elixir.Enumerable.List.«reduce/3» (Dispatcher.ofTable table (depth + 1)) (Term.list entries)
        (.tuple #[.atom "cont", .tuple #[.atom "ok", acc]]) (listingStep side) =
      .ok (.tuple #[.atom "done", .tuple #[.atom "ok", onto (entries.filter (keep side)) acc]])
  | [], _, _ => rfl
  | entry :: entries, acc, maps => by
    obtain ⟨head, rest⟩ := allMaps_cons maps
    rw [Term.list_cons, Elixir.Enumerable.List.«reduce/3»]
    simp only [listing_step depth side entry acc head, Lynx.Except.ok_bind]
    by_cases kept : keep side entry
    · simp only [kept, ↓reduceIte, List.filter_cons]
      exact listing_reduce depth side entries _ rest
    · simp only [kept, Bool.false_eq_true, ↓reduceIte, List.filter_cons]
      exact listing_reduce depth side entries _ rest

theorem onto_list : ∀ (entries acc : List Term),
    onto entries (Term.list acc) = Term.list (entries.reverse ++ acc)
  | [], _ => rfl
  | entry :: entries, acc => by
    have := onto_list entries (entry :: acc)
    simp only [onto, List.foldl_cons] at this ⊢
    simp [this]

theorem reverse_onto : ∀ (entries acc : List Term),
    Erlang.lists.«reverse/2» (Term.list entries) (Term.list acc) =
      .ok (Term.list (entries.reverse ++ acc))
  | [], _ => rfl
  | entry :: entries, acc => by
    rw [Term.list_cons, Erlang.lists.«reverse/2», ← Term.list_cons, reverse_onto entries (entry :: acc)]
    simp

theorem reverse_list (entries : List Term) :
    Erlang.lists.«reverse/1» (Term.list entries) = .ok (Term.list entries.reverse) := by
  have := reverse_onto entries []
  simp only [List.append_nil] at this
  rw [← this]
  match entries with
  | [] => rfl
  | [_] => rfl
  | [_, _] => rfl
  | _ :: _ :: _ :: _ => rfl

theorem build_list (dispatch : Dispatcher) (entries : List Term) (spec : Term) :
    Elixir.GridCodec.Lookup.«build_group/2» dispatch (Term.list entries) spec =
      Elixir.GridCodec.Lookup.«reduce_enum/2» dispatch (Term.list entries) spec := by
  cases entries <;> rfl

theorem reduce_list (dispatch : Dispatcher) (entries : List Term) (acc step : Term) :
    Elixir.Enum.«reduce_while/3» dispatch (Term.list entries) acc step =
      (Elixir.Enumerable.List.«reduce/3» dispatch (Term.list entries)
        (.tuple #[.atom "cont", acc]) step >>= Erlang.erlang.«element/2» (.integer 2)) := by
  cases entries <;> rfl

theorem listingLaw (depth : Nat) (entries side : Term)
    (requires : «filtered_lists_keep_matching_entries_in_order:requires/2» entries side =
      .ok Term.true) :
    «filtered_lists_keep_matching_entries_in_order:ensures/2»
        (Dispatcher.ofTable table (depth + 1)) entries side = .ok Term.true := by
  obtain ⟨list, rfl, maps⟩ := maps_shape entries requires
  have into : Term.getMapKeys [.atom "into"] (listingSpec side) = [.atom "list"] := rfl
  have spec : «listing/1» side = .ok (listingSpec side) := rfl
  simp only [«filtered_lists_keep_matching_entries_in_order:ensures/2», spec, Lynx.Except.ok_bind,
    build_list, Elixir.GridCodec.Lookup.«reduce_enum/2», into, Lynx.Except.pure_eq_ok,
    Elixir.GridCodec.Lookup.«init_acc/1», reduce_list]
  have reduced := listing_reduce depth side list .nil maps
  have ordered := onto_list (list.filter (keep side)) []
  simp only [List.append_nil] at ordered
  rw [ordered] at reduced
  simp only [listingStep] at reduced
  simp only [reduced, Lynx.Except.ok_bind]
  have picked : Erlang.erlang.«element/2» (.integer 2)
      (.tuple #[.atom "done", .tuple #[.atom "ok", Term.list (list.filter (keep side)).reverse]]) =
      .ok (.tuple #[.atom "ok", Term.list (list.filter (keep side)).reverse]) := rfl
  simp only [picked, Lynx.Except.ok_bind, Elixir.GridCodec.Lookup.«finalize_acc/2», reverse_list,
    List.reverse_reverse, kept_list side list maps, Erlang.erlang.«=:=/2_self»]

def keyedSpec : Term :=
  .map
    [(.atom "into", .atom "map"), (.atom "source", .tuple #[.atom "group", .atom "items"]),
      (.atom "filters", .nil), (.atom "keys", Term.list [.tuple #[.atom "all", .atom "id"]]),
      (.atom "name", .atom "by_id")]

abbrev keyedStep : Term :=
  .function false "Elixir.GridCodec.Lookup" "-reduce_enum/2-fun-0-" 2 #[keyedSpec]

/-- Map pairs after putting each entry under its `id`, most recent first. -/
def index : List Term → List (Term × Term) → List (Term × Term)
  | [], pairs => pairs
  | entry :: entries, pairs => index entries ((field entry (.atom "id"), entry) :: pairs)

theorem keyed_step (depth : Nat) (entry : Term) (pairs : List (Term × Term)) (map : IsMap entry) :
    (Dispatcher.ofTable table (depth + 1)).pure keyedStep #[entry, .tuple #[.atom "ok", .map pairs]] =
      .ok (.tuple #[.atom "cont",
        .tuple #[.atom "ok", .map ((field entry (.atom "id"), entry) :: pairs)]]) := by
  cases entry <;> simp only [IsMap] at map
  rename_i entryPairs
  have filters : Term.getMapKeys [.atom "filters"] keyedSpec = [.nil] := rfl
  have into : Term.getMapKeys [.atom "into"] keyedSpec = [.atom "map"] := rfl
  have keys : Term.getMapKeys [.atom "keys"] keyedSpec =
      [Term.list [.tuple #[.atom "all", .atom "id"]]] := rfl
  have different : Erlang.erlang.«==/2» (.atom "map") (.atom "list") = .ok Term.false := rfl
  simp only [keyedStep, Erlang.program.«Elixir.GridCodec.Lookup:-reduce_enum/2-fun-0-/2».pure,
    Elixir.GridCodec.Lookup.«-reduce_enum/2-fun-0-/3», Elixir.GridCodec.Lookup.«unwrap_entry/1»,
    Elixir.GridCodec.Lookup.«reduce_step/3», Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok, filters,
    into, Elixir.GridCodec.Lookup.«passes_filters?/2», different,
    Elixir.GridCodec.Lookup.«reduce_map_step/3», keys, Elixir.GridCodec.Lookup.«extract_key/2»,
    get_map (entry := .map entryPairs) trivial,
    Elixir.GridCodec.Lookup.«put_mapped/3», Erlang.maps.«put/3»]
  rfl

theorem keyed_reduce (depth : Nat) : ∀ (entries : List Term) (pairs : List (Term × Term)),
    AllMaps entries →
    Elixir.Enumerable.List.«reduce/3» (Dispatcher.ofTable table (depth + 1)) (Term.list entries)
        (.tuple #[.atom "cont", .tuple #[.atom "ok", .map pairs]]) keyedStep =
      .ok (.tuple #[.atom "done", .tuple #[.atom "ok", .map (index entries pairs)]])
  | [], _, _ => rfl
  | entry :: entries, pairs, maps => by
    obtain ⟨head, rest⟩ := allMaps_cons maps
    rw [Term.list_cons, Elixir.Enumerable.List.«reduce/3»]
    simp only [keyed_step depth entry pairs head, Lynx.Except.ok_bind, index]
    exact keyed_reduce depth entries _ rest

theorem indexed_list : ∀ (entries : List Term) (pairs : List (Term × Term)), AllMaps entries →
    «indexed/2» (Term.list entries) (.map pairs) = .ok (.map (index entries pairs))
  | [], _, _ => rfl
  | entry :: entries, pairs, maps => by
    obtain ⟨head, rest⟩ := allMaps_cons maps
    simp only [«indexed/2», get_map head, Lynx.Except.ok_bind, Erlang.maps.«put/3»,
      index]
    exact indexed_list entries _ rest

theorem keyedLaw (depth : Nat) (entries : Term)
    (requires : «keyed_maps_keep_the_last_entry_per_key:requires/1» entries = .ok Term.true) :
    «keyed_maps_keep_the_last_entry_per_key:ensures/1» (Dispatcher.ofTable table (depth + 1))
        entries = .ok Term.true := by
  obtain ⟨list, rfl, maps⟩ := maps_shape entries requires
  have into : Term.getMapKeys [.atom "into"] keyedSpec = [.atom "map"] := rfl
  have spec : «keyed/0» = .ok keyedSpec := rfl
  have reduced := keyed_reduce depth list [] maps
  simp only [keyedStep] at reduced
  have picked : Erlang.erlang.«element/2» (.integer 2)
      (.tuple #[.atom "done", .tuple #[.atom "ok", .map (index list [])]]) =
      .ok (.tuple #[.atom "ok", .map (index list [])]) := rfl
  simp only [«keyed_maps_keep_the_last_entry_per_key:ensures/1», spec, Lynx.Except.ok_bind,
    build_list, Elixir.GridCodec.Lookup.«reduce_enum/2», into, Lynx.Except.pure_eq_ok,
    Elixir.GridCodec.Lookup.«init_acc/1», reduce_list, reduced, picked,
    Elixir.GridCodec.Lookup.«finalize_acc/2», indexed_list list [] maps, Erlang.erlang.«=:=/2_self»]

end GridCodecProofs.Lookup
