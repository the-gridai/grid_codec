module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.JsonTest
public import Erlang.program

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.Json

open Lynx
open Elixir.GridCodec.Lynx.JsonTest

abbrev table := Erlang.program.fun_table

abbrev echo : Term := .atom "Elixir.GridCodec.Lynx.JsonEcho"

abbrev structFun : Term := .function false "Elixir.Kernel" "-struct/2-fun-0-" 2 #[]

abbrev reduceFun : Term := .function false "Elixir.Enum" "-reduce/3-fun-0-" 3 #[structFun]

/-- The bindings of the struct `JsonEcho.__struct__/0` returns, taken from the
translation: a map's entries have no order to restate. -/
def base : List (Term × Term) :=
  match Elixir.GridCodec.Lynx.JsonEcho.«__struct__/0» with
  | .ok (.map entries) => entries
  | _ => []

/-- The keys `JsonEcho.__fields__/0` lists. -/
def field (key : Term) : Prop := key = .atom "count" ∨ key = .atom "enabled"

/-- The struct map `build_struct/2` passes to `Kernel.struct/2`: each field
read from the input map, put in turn. -/
abbrev read (count enabled : Term) : List (Term × Term) :=
  Term.mapPut (.atom "enabled") enabled (Term.mapPut (.atom "count") count [])

/-- The bindings of `read`, whatever order `maps:put/3` keeps them in. -/
theorem entry_cases (count enabled : Term) {entry : Term × Term}
    (member : entry ∈ Term.mapEntries (read count enabled)) :
    entry = (.atom "count", count) ∨ entry = (.atom "enabled", enabled) := by
  have inside := Term.mem_of_mem_mapEntries member
  simp [read, Term.mapPut] at inside
  rcases inside with same | same <;> simp [same]

theorem lookup (entries : List (Term × Term)) (key : Term) :
    Term.getMapKeys [key] (.map entries) = (Term.mapLookup entries key).toList := by
  show ([key].mapM (Term.mapLookup entries)).getD [] = _
  cases found : Term.mapLookup entries key <;> simp [List.mapM_cons, found]

/-- `Map.get/2` on a map always returns. -/
theorem get_ok (pairs : List (Term × Term)) (key : Term) :
    ∃ value, Elixir.Map.«get/2» (.map pairs) key = .ok value := by
  cases found : Term.mapLookup pairs key <;>
    simp [Elixir.Map.«get/2», Elixir.Map.«get/3», lookup, found]

/-- The reference read of a field always returns. -/
theorem pick_ok (pairs : List (Term × Term)) (name : String) :
    ∃ value, «pick/2» (.map pairs) (.atom name) = .ok value := by
  cases found : Term.mapLookup pairs (.atom name)
  · simp only [«pick/2», Erlang.maps.«find/2», found, Erlang.erlang.«atom_to_binary/1»,
      Erlang.erlang.«atom_to_binary/2», Lynx.Except.ok_bind]
    exact get_ok _ _
  · simp [«pick/2», Erlang.maps.«find/2», found]

/-- `build_struct/2` reads each field exactly as the reference does. -/
theorem collect (pairs : List (Term × Term)) (key acc : Term) :
    Elixir.GridCodec.Json.«-build_struct/2-fun-0-/3» (.map pairs) key acc =
      («pick/2» (.map pairs) key >>= fun value => Erlang.maps.«put/3» key value acc) := rfl

theorem collected (depth : Nat) (pairs : List (Term × Term)) (count enabled : Term)
    (readCount : «pick/2» (.map pairs) (.atom "count") = .ok count)
    (readEnabled : «pick/2» (.map pairs) (.atom "enabled") = .ok enabled) :
    Elixir.Enum.«reduce/3» (Dispatcher.ofTable table depth)
        (Term.list [.atom "count", .atom "enabled"]) (.map [])
        (.function false "Elixir.GridCodec.Json" "-build_struct/2-fun-0-" 2 #[.map pairs]) =
      .ok (.map (read count enabled)) := by
  simp [Elixir.Enum.«reduce/3», Erlang.erlang.«is_list/1», Elixir.Enum.«-reduce/3-lists^foldl/2-/3»,
    collect, readCount, readEnabled, Erlang.maps.«put/3», Erlang.erlang.«is_function/2»]

theorem keep (entry : Term × Term) (entries : List (Term × Term)) (key : Term)
    (present : (Term.mapLookup entries key).isSome) :
    (Term.mapLookup (Term.mapPut entry.1 entry.2 entries) key).isSome := by
  rw [Term.mapLookup_mapPut]
  split <;> simp_all

/-- One step of `Kernel.struct/2` over a field already in the struct. -/
theorem update (depth : Nat) (key value : Term) (entries : List (Term × Term)) (isField : field key)
    (present : (Term.mapLookup entries key).isSome) :
    Dispatcher.pure (Dispatcher.ofTable table (depth + 1)) reduceFun #[key, value, .map entries] =
      .ok (.map (Term.mapPut key value entries)) := by
  obtain ⟨found, hit⟩ := Option.isSome_iff_exists.mp present
  have some : (entries.find? fun entry =>
      Term.equalExact (Term.fuel key entry.1) key entry.1).isSome := by
    simpa [Term.mapLookup, Option.isSome_map] using present
  obtain ⟨⟨k, v⟩, member, matched⟩ := List.find?_isSome.mp some
  rcases isField with rfl | rfl <;>
    simp [Elixir.Enum.«-reduce/3-fun-0-/4», Elixir.Kernel.«-struct/2-fun-0-/2», lookup, hit,
      Erlang.erlang.«is_map/1», Erlang.maps.«update/3»] <;>
    exact ⟨k, ⟨v, member⟩, by simpa using matched⟩

theorem fold (depth : Nat) : ∀ (rest entries : List (Term × Term)),
    (∀ entry ∈ rest, field entry.1) →
    (Term.mapLookup entries (.atom "count")).isSome →
    (Term.mapLookup entries (.atom "enabled")).isSome →
    rest.foldlM (fun acc entry =>
        Dispatcher.pure (Dispatcher.ofTable table (depth + 1)) reduceFun #[entry.1, entry.2, acc])
        (.map entries) =
      .ok (.map (Term.mapPutAll entries rest))
  | [], _, _, _, _ => rfl
  | entry :: rest, entries, fields, count, enabled => by
    have isField := fields entry (List.mem_cons_self ..)
    have present : (Term.mapLookup entries entry.1).isSome := by
      rcases isField with same | same <;> rw [same] <;> assumption
    rw [List.foldlM_cons, update depth entry.1 entry.2 entries isField present]
    show List.foldlM _ (Term.map (Term.mapPut entry.1 entry.2 entries)) rest = _
    rw [fold depth rest (Term.mapPut entry.1 entry.2 entries)
      (fun other member => fields other (List.mem_cons_of_mem _ member))
      (keep _ entries _ count) (keep _ entries _ enabled)]
    rfl

theorem fresh (depth : Nat) :
    Erlang.erlang.«apply/3» (Dispatcher.ofTable table depth) echo (.atom "__struct__") .nil =
      (.ok (.map base) : Except Exception Term) := by
  have resolve : (Dispatcher.ofTable table depth).resolve echo (.atom "__struct__") 0 =
      some (.function true "Elixir.GridCodec.Lynx.JsonEcho" "__struct__" 0 #[]) := by
    cases depth <;> rfl
  unfold Erlang.erlang.«apply/3»
  simp only [Term.properList?, List.length_nil]
  rw [resolve]
  change (Dispatcher.ofTable table depth).pure
    (.function true "Elixir.GridCodec.Lynx.JsonEcho" "__struct__" 0 #[]) #[] = _
  rw [Erlang.program.«Elixir.GridCodec.Lynx.JsonEcho:__struct__/0».pure]
  rfl

theorem read_fields (count enabled : Term) :
    ∀ entry ∈ Term.mapEntries (read count enabled), field entry.1 := by
  intro entry member
  rcases entry_cases count enabled member with rfl | rfl
  · exact Or.inl rfl
  · exact Or.inr rfl

theorem structured (depth : Nat) (count enabled : Term) :
    Elixir.Kernel.«struct/2» (Dispatcher.ofTable table (depth + 3)) echo (.map (read count enabled)) =
      .ok (.map (Term.mapPutAll base (Term.mapEntries (read count enabled)))) := by
  rw [show Dispatcher.ofTable table (depth + 3) =
      Dispatcher.step table (some (Dispatcher.ofTable table (depth + 2))) from rfl]
  simp only [Elixir.Kernel.«struct/2», Elixir.Kernel.«struct/3», Dispatcher.step]
  have noKeys : Term.getMapKeys [.atom "__struct__"] echo = [] := rfl
  have validated : Elixir.Kernel.«validate_struct!/3» (.map base) echo (.integer 0) =
      .ok (.map base) := by
    simp [Elixir.Kernel.«validate_struct!/3», lookup, base, Elixir.GridCodec.Lynx.JsonEcho.«__struct__/0»,
      Term.mapLookup]
  simp only [noKeys, fresh, validated, Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
  rw [show Dispatcher.ofTable table (depth + 2) =
      Dispatcher.step table (some (Dispatcher.ofTable table (depth + 1))) from rfl]
  simp only [Elixir.Kernel.«struct/3», Dispatcher.step]
  simp [Erlang.erlang.«is_atom/1», Elixir.Enum.«reduce/3», Erlang.erlang.«is_list/1»,
    Term.getMapKeys]
  simp only [Erlang.maps.«fold/3», Lynx.dispatch_except]
  exact fold depth _ base (read_fields count enabled) rfl rfl

/-! Lookups in the built struct. -/

theorem lookup_append (front back : List (Term × Term)) (key : Term) :
    Term.mapLookup (front ++ back) key =
      (Term.mapLookup front key).or (Term.mapLookup back key) := by
  unfold Term.mapLookup
  rw [List.find?_append]
  cases front.find? (fun entry => Term.equalExact (Term.fuel key entry.1) key entry.1) <;> rfl

theorem present_of_lookup (entries : List (Term × Term)) (key value : Term)
    (found : Term.mapLookup entries key = some value) :
    ∃ entry ∈ entries, Term.equalExact (Term.fuel key entry.1) key entry.1 = true := by
  unfold Term.mapLookup at found
  cases hit : entries.find? (fun entry => Term.equalExact (Term.fuel key entry.1) key entry.1) with
  | none =>
    simp only [hit, Option.map_none] at found
    cases found
  | some entry =>
    exact ⟨entry, List.mem_of_find?_eq_some hit,
      List.find?_some (p := fun (entry : Term × Term) => Term.equalExact (Term.fuel key entry.1) key entry.1) hit⟩

theorem lookup_some (entries : List (Term × Term)) (key value : Term)
    (only : ∀ entry ∈ entries,
      Term.equalExact (Term.fuel key entry.1) key entry.1 = true → entry.2 = value)
    (hit : ∃ entry ∈ entries, Term.equalExact (Term.fuel key entry.1) key entry.1 = true) :
    Term.mapLookup entries key = some value := by
  unfold Term.mapLookup
  cases found : entries.find? (fun entry => Term.equalExact (Term.fuel key entry.1) key entry.1) with
  | none =>
    obtain ⟨entry, member, matched⟩ := hit
    have missing := List.find?_eq_none.mp found entry member
    exact absurd matched missing
  | some entry =>
    simp only [Option.map_some]
    rw [only entry (List.mem_of_find?_eq_some found)
      (List.find?_some (p := fun (entry : Term × Term) => Term.equalExact (Term.fuel key entry.1) key entry.1) found)]

theorem lookup_none (entries : List (Term × Term)) (key : Term)
    (absent : ∀ entry ∈ entries, Term.equalExact (Term.fuel key entry.1) key entry.1 = false) :
    Term.mapLookup entries key = none := by
  unfold Term.mapLookup
  rw [List.find?_eq_none.mpr (fun entry member => by rw [absent entry member]; exact Bool.false_ne_true)]
  rfl

/-- The bindings of the struct the reference builds. -/
abbrev expected (count enabled : Term) : List (Term × Term) :=
  [(.atom "__struct__", echo), (.atom "count", count), (.atom "enabled", enabled)]

theorem field_lookup (count enabled : Term) (name : String) (value : Term)
    (listed : Term.mapLookup (read count enabled) (.atom name) = some value)
    (only : ∀ entry ∈ Term.mapEntries (read count enabled),
      Term.equalExact (Term.fuel (.atom name) entry.1) (.atom name) entry.1 = true →
        entry.2 = value) :
    Term.mapLookup (Term.mapEntries (read count enabled)).reverse (.atom name) = some value := by
  rw [← Term.mapLookup_mapEntries] at listed
  obtain ⟨entry, member, matched⟩ := present_of_lookup _ _ _ listed
  apply lookup_some
  · intro other member' hit
    exact only other (List.mem_reverse.mp member') hit
  · exact ⟨entry, List.mem_reverse.mpr member, matched⟩

theorem lookups (count enabled key : Term) :
    Option.Rel (fun a b => Term.compareExact (Term.fuel a b) a b = .eq)
      (Term.mapLookup (Term.mapPutAll base (Term.mapEntries (read count enabled))) key)
      (Term.mapLookup (expected count enabled) key) := by
  rw [Term.mapLookup_mapPutAll]
  by_cases isEnabled : key = .atom "enabled"
  · subst isEnabled
    have got := field_lookup count enabled "enabled" enabled (by simp [read, Term.mapPut, Term.mapLookup])
      (fun entry member hit => by
        rcases entry_cases count enabled member with rfl | rfl
        · simp at hit
        · rfl)
    rw [got]
    simp [Term.mapLookup]
  by_cases isCount : key = .atom "count"
  · subst isCount
    have got := field_lookup count enabled "count" count (by simp [read, Term.mapPut, Term.mapLookup])
      (fun entry member hit => by
        rcases entry_cases count enabled member with rfl | rfl
        · rfl
        · simp at hit)
    rw [got]
    simp [Term.mapLookup]
  have missing : Term.mapLookup (Term.mapEntries (read count enabled)).reverse key = none := by
    apply lookup_none
    intro entry member
    rcases entry_cases count enabled (List.mem_reverse.mp member) with rfl | rfl <;>
      simp [isEnabled, isCount]
  rw [missing]
  by_cases isStruct : key = .atom "__struct__"
  · subst isStruct
    simp [base, Elixir.GridCodec.Lynx.JsonEcho.«__struct__/0», Term.mapLookup]
  · simp [base, Elixir.GridCodec.Lynx.JsonEcho.«__struct__/0», Term.mapLookup, isEnabled, isCount,
      isStruct]

/-- The adapter's result equals a reference struct that binds the same values,
whatever order either lists its entries in. -/
theorem tuples (count enabled options : Term) (b : List (Term × Term))
    (same : ∀ q, Term.mapLookup b q = Term.mapLookup (expected count enabled) q) :
    Erlang.erlang.«=:=/2»
        (.tuple #[.atom "ok",
          .tuple #[.map (Term.mapPutAll base (Term.mapEntries (read count enabled))), options]])
        (.tuple #[.atom "ok", .tuple #[.map b, options]]) =
      .ok Term.true := by
  have maps := Term.map_compareExact_eq_of_lookup
    (Term.mapPutAll base (Term.mapEntries (read count enabled))) b fun q => by
      rw [same q]
      exact lookups count enabled q
  simp [Erlang.erlang.«=:=/2», Term.compareExact_tuple, List.compareLex, maps]

/-! The whole adapter. -/

theorem listed (depth : Nat) :
    Erlang.erlang.«apply/3» (Dispatcher.ofTable table depth) echo (.atom "__fields__") .nil =
      (.ok (Term.list [.atom "count", .atom "enabled"]) : Except Exception Term) := by
  have resolve : (Dispatcher.ofTable table depth).resolve echo (.atom "__fields__") 0 =
      some (.function true "Elixir.GridCodec.Lynx.JsonEcho" "__fields__" 0 #[]) := by
    cases depth <;> rfl
  unfold Erlang.erlang.«apply/3»
  simp only [Term.properList?, List.length_nil]
  rw [resolve]
  change (Dispatcher.ofTable table depth).pure
    (.function true "Elixir.GridCodec.Lynx.JsonEcho" "__fields__" 0 #[]) #[] = _
  rw [Erlang.program.«Elixir.GridCodec.Lynx.JsonEcho:__fields__/0».pure]
  rfl

theorem encoded (depth : Nat) (struct options : Term) :
    Erlang.erlang.«apply/3» (Dispatcher.ofTable table depth) echo (.atom "encode")
        (Term.list [struct, options]) =
      (.ok (.tuple #[.atom "ok", .tuple #[struct, options]]) : Except Exception Term) := by
  have resolve : (Dispatcher.ofTable table depth).resolve echo (.atom "encode") 2 =
      some (.function true "Elixir.GridCodec.Lynx.JsonEcho" "encode" 2 #[]) := by
    cases depth <;> rfl
  unfold Erlang.erlang.«apply/3»
  simp only [Term.properList?, Option.map_some, List.length_cons, List.length_nil,
    Nat.reduceAdd]
  rw [resolve]
  change (Dispatcher.ofTable table depth).pure
    (.function true "Elixir.GridCodec.Lynx.JsonEcho" "encode" 2 #[]) #[struct, options] = _
  rw [Erlang.program.«Elixir.GridCodec.Lynx.JsonEcho:encode/2».pure]
  rfl

theorem fromMap (depth : Nat) (pairs : List (Term × Term)) (options header count enabled : Term)
    (chosen : Elixir.Keyword.«get/3» options (.atom "header") (.atom "true") = .ok header)
    (readCount : «pick/2» (.map pairs) (.atom "count") = .ok count)
    (readEnabled : «pick/2» (.map pairs) (.atom "enabled") = .ok enabled) :
    Elixir.GridCodec.Json.«from_map/3» (Dispatcher.ofTable table (depth + 3)) (.map pairs) echo options =
      .ok (.tuple #[.atom "ok",
        .tuple #[.map (Term.mapPutAll base (Term.mapEntries (read count enabled))),
          Term.list [.tuple #[.atom "header", header]]]]) := by
  have noFields : Term.getMapKeys [.atom "__fields__"] echo = [] := rfl
  simp only [Elixir.GridCodec.Json.«from_map/3», Elixir.GridCodec.Json.«build_struct/2»,
    Erlang.erlang.«is_map/1», Erlang.erlang.«is_atom/1»]
  simp [noFields, listed, collected _ pairs count enabled readCount readEnabled, structured, chosen]
  rw [encoded]
  rfl

end GridCodecProofs.Json
