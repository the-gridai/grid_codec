module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.BreakingPolicyTest
public import Erlang.program

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.BreakingPolicy

open Lynx
open Elixir.GridCodec.Lynx.BreakingPolicyTest

abbrev table := Erlang.program.fun_table

/-- A term exactly equals an atom only when it is that atom. -/
theorem atomExact (term : Term) (name : String) :
    Term.compareExact (Term.fuel term (.atom name)) term (.atom name) = .eq ↔ term = .atom name := by
  rw [Term.compareExact_step]
  cases term <;> simp [Term.Compare.compareStep]

/-- Whether a term is the named atom. -/
def isAtom (term : Term) (name : String) : Bool :=
  match term with
  | .atom other => other == name
  | _ => false

theorem atomFind (term : Term) (name : String) :
    decide (Term.compareExact (Term.fuel term (.atom name)) term (.atom name) = .eq) =
      isAtom term name := by
  rw [Term.compareExact_step]
  cases term
  case atom other =>
    simp only [Term.Compare.compareStep, isAtom, Std.compare_eq_iff_eq]
    by_cases same : other = name <;> simp [same]
  all_goals simp [Term.Compare.compareStep, isAtom]

theorem isAtom_iff (term : Term) (name : String) : isAtom term name = true ↔ term = .atom name := by
  cases term <;> simp [isAtom]

/-- The documentation rules that default to `info`. -/
def added (rule : Term) : Bool :=
  isAtom rule "DOC_ENUM_VALUE_DOC_ADDED" || isAtom rule "DOC_GROUP_FIELD_DOC_ADDED" ||
    isAtom rule "DOC_GROUP_DOC_ADDED" || isAtom rule "DOC_FIELD_DOC_ADDED"

/-- What the documentation severity table binds. Proofs read the table the
translation builds through lookups, so the order here is not a claim about it. -/
def docsBindings : List (Term × Term) :=
    [(.atom "DOC_FIELD_DOC_ADDED", .atom "info"),
      (.atom "DOC_GROUP_DOC_ADDED", .atom "info"),
      (.atom "DOC_GROUP_FIELD_DOC_ADDED", .atom "info"),
      (.atom "DOC_ENUM_VALUE_DOC_ADDED", .atom "info"),
      (.atom "DOC_FIELD_DOC_CHANGED", .atom "warning"),
      (.atom "DOC_ENUM_VALUE_DOC_CHANGED", .atom "warning"),
      (.atom "DOC_ENUM_VALUE_DOC_REMOVED", .atom "warning"),
      (.atom "DOC_FIELD_DOC_REMOVED", .atom "warning"),
      (.atom "DOC_GROUP_DOC_CHANGED", .atom "warning"),
      (.atom "DOC_GROUP_DOC_REMOVED", .atom "warning"),
      (.atom "DOC_GROUP_FIELD_DOC_CHANGED", .atom "warning"),
      (.atom "DOC_GROUP_FIELD_DOC_REMOVED", .atom "warning")]

/-- Lookups in the documentation severity table, by cases on the queried rule.
Each named rule is substituted and both lookups computed, and every other query
misses both tables, so the work does not depend on the order the BEAM lists the
translated map literal in, which follows atom creation order. -/
macro "docs_lookups" : tactic => `(tactic| (
  intro q
  cases q
  case atom name =>
    by_cases h0 : name = "DOC_FIELD_DOC_ADDED"
    · subst h0; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h1 : name = "DOC_GROUP_DOC_ADDED"
    · subst h1; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h2 : name = "DOC_GROUP_FIELD_DOC_ADDED"
    · subst h2; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h3 : name = "DOC_ENUM_VALUE_DOC_ADDED"
    · subst h3; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h4 : name = "DOC_FIELD_DOC_CHANGED"
    · subst h4; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h5 : name = "DOC_ENUM_VALUE_DOC_CHANGED"
    · subst h5; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h6 : name = "DOC_ENUM_VALUE_DOC_REMOVED"
    · subst h6; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h7 : name = "DOC_FIELD_DOC_REMOVED"
    · subst h7; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h8 : name = "DOC_GROUP_DOC_CHANGED"
    · subst h8; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h9 : name = "DOC_GROUP_DOC_REMOVED"
    · subst h9; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h10 : name = "DOC_GROUP_FIELD_DOC_CHANGED"
    · subst h10; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    by_cases h11 : name = "DOC_GROUP_FIELD_DOC_REMOVED"
    · subst h11; simp [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil]
    simp only [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil,
      Lynx.Term.compareExact_eq_atom, Lynx.Term.atom.injEq, h0, h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, ite_false]
  all_goals simp only [GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil,
    Lynx.Term.compareExact_eq_atom, reduceCtorEq, ite_false]))

theorem docsDefault (entries : List (Term × Term))
    (same : ∀ q, Term.mapLookup entries q = Term.mapLookup docsBindings q) (rule : Term) :
    Elixir.Map.«get/3» (.map entries) rule (.atom "warning") =
      .ok (if added rule then .atom "info" else .atom "warning") := by
  have keys := GridCodecProofs.keysOf _ _ same
  simp only [Elixir.Map.«get/3», ↓keys]
  simp only [docsBindings, Term.getMapKeys, List.mapM_cons, List.mapM_nil,
    List.find?_cons, List.find?_nil]
  cases rule
  case atom name =>
    simp only [isAtom, added]
    by_cases n0 : name = "DOC_ENUM_VALUE_DOC_ADDED"
    · subst n0; rfl
    by_cases n1 : name = "DOC_GROUP_FIELD_DOC_ADDED"
    · subst n1; rfl
    by_cases n2 : name = "DOC_GROUP_DOC_ADDED"
    · subst n2; rfl
    by_cases n3 : name = "DOC_FIELD_DOC_ADDED"
    · subst n3; rfl
    by_cases n4 : name = "DOC_GROUP_FIELD_DOC_REMOVED"
    · subst n4; rfl
    by_cases n5 : name = "DOC_GROUP_FIELD_DOC_CHANGED"
    · subst n5; rfl
    by_cases n6 : name = "DOC_GROUP_DOC_REMOVED"
    · subst n6; rfl
    by_cases n7 : name = "DOC_GROUP_DOC_CHANGED"
    · subst n7; rfl
    by_cases n8 : name = "DOC_FIELD_DOC_REMOVED"
    · subst n8; rfl
    by_cases n9 : name = "DOC_ENUM_VALUE_DOC_REMOVED"
    · subst n9; rfl
    by_cases n10 : name = "DOC_ENUM_VALUE_DOC_CHANGED"
    · subst n10; rfl
    by_cases n11 : name = "DOC_FIELD_DOC_CHANGED"
    · subst n11; rfl
    simp [n0, n1, n2, n3, n4, n5, n6, n7, n8, n9, n10, n11]
  all_goals rfl

theorem defaults (rule category : Term) :
    Elixir.GridCodec.Breaking.Policy.«default_severity/2» rule category =
      «default/2» rule category := by
  simp only [Elixir.GridCodec.Breaking.Policy.«default_severity/2», «default/2»]
  simp (disch := (simp only [docsBindings]; docs_lookups)) only [docsDefault]
  split <;> split <;> simp_all [added, isAtom_iff]
  all_goals
    rename_i added
    rcases added with ((rfl | rfl) | rfl) | rfl <;> rfl

def field (entry key : Term) : Term :=
  match Term.getMapKeys [key] entry with
  | [value] => value
  | _ => .atom "nil"

theorem get_map (pairs : List (Term × Term)) (key : Term) :
    Elixir.Map.«get/2» (.map pairs) key = .ok (field (.map pairs) key) := by
  simp only [Elixir.Map.«get/2», Elixir.Map.«get/3», field]
  rcases Term.getMapKeys [key] (.map pairs) with _ | ⟨value, _ | ⟨other, rest⟩⟩ <;> rfl

theorem severity (rule category : Term) (pairs : List (Term × Term)) :
    Elixir.GridCodec.Breaking.Policy.«severity_for/3» rule category (.map pairs) =
      «expected/3» rule category (.map pairs) := by
  simp only [Elixir.GridCodec.Breaking.Policy.«severity_for/3», «expected/3», get_map,
    Lynx.Except.ok_bind, Lynx.Except.guard_eq, Lynx.Except.tryWith_ok, defaults]
  generalize field (.map pairs) rule = value
  cases value
  case atom name =>
    by_cases absent : name = "nil"
    · subst absent; rfl
    by_cases off : name = "false"
    · subst off; rfl
    simp [Term.isMember, absent, off]
  all_goals rfl

theorem proper_shape (term : Term) (requires : «proper?/1» term = .ok Term.true) :
    ∃ list, term = Term.list list := by
  cases term with
  | nil => exact ⟨[], rfl⟩
  | cons head rest =>
    obtain ⟨list, rfl⟩ := proper_shape rest (by simpa [«proper?/1»] using requires)
    exact ⟨head :: list, rfl⟩
  | _ => simp [«proper?/1», Term.true] at requires

theorem member_listed (value : Term) : ∀ list : List Term,
    Erlang.lists.«member/2» value (Term.list list) = «listed?/2» value (Term.list list)
  | [] => rfl
  | head :: rest => by
    simp only [Erlang.lists.«member/2», «listed?/2», Erlang.erlang.«=:=/2»,
      member_listed value rest]
    by_cases same : Term.equalExact (Term.fuel value head) value head = true <;>
      simp [Term.true, Term.false]

theorem listed_ok (value : Term) : ∀ list : List Term,
    ∃ result, «listed?/2» value (Term.list list) = .ok result
  | [] => ⟨_, rfl⟩
  | head :: rest => by
    obtain ⟨result, found⟩ := listed_ok value rest
    simp only [«listed?/2», Erlang.erlang.«=:=/2», found]
    by_cases same : Term.equalExact (Term.fuel value head) value head = true
    · simp only [same, ↓reduceIte]; exact ⟨_, rfl⟩
    · simp only [same, Bool.false_eq_true, ↓reduceIte]; exact ⟨_, rfl⟩

theorem list_is_list (list : List Term) : Erlang.erlang.«is_list/1» (Term.list list) = .ok Term.true := by
  cases list <;> rfl

theorem lookup (entries : List (Term × Term)) (key : Term) :
    Term.getMapKeys [key] (.map entries) = (Term.mapLookup entries key).toList := by
  show ([key].mapM (Term.mapLookup entries)).getD [] = _
  cases found : Term.mapLookup entries key <;> simp [List.mapM_cons, found]

theorem lookupTwo (entries : List (Term × Term)) (first second : Term) :
    Term.getMapKeys [first, second] (.map entries) =
      match Term.mapLookup entries first, Term.mapLookup entries second with
      | some x, some y => [x, y]
      | _, _ => [] := by
  show ([first, second].mapM (Term.mapLookup entries)).getD [] = _
  cases one : Term.mapLookup entries first <;> cases two : Term.mapLookup entries second <;>
    simp [List.mapM_cons, one, two]

theorem blockingLaw (dispatch : Dispatcher) (issue failOn : Term)
    (requires : «issues_block_exactly_on_listed_severities:requires/2» issue failOn =
      .ok Term.true) :
    «issues_block_exactly_on_listed_severities:ensures/2» dispatch issue failOn = .ok Term.true := by
  cases issue
  case map entries =>
    simp only [«issues_block_exactly_on_listed_severities:requires/2», lookup,
      Erlang.erlang.«is_map_key/2»] at requires
    cases struct : Term.mapLookup entries (.atom "__struct__") <;>
      simp [struct, Term.true, Term.false] at requires
    rename_i module
    obtain ⟨⟨isIssue, hasSeverity⟩, properList⟩ := requires
    have issueModule : module = .atom "Elixir.GridCodec.Breaking.Issue" := by
      by_cases same : Term.equalExact (Term.fuel module (.atom "Elixir.GridCodec.Breaking.Issue")) module
          (.atom "Elixir.GridCodec.Breaking.Issue") = true
      · simpa [atomExact] using same
      · simp only [Bool.not_eq_true] at same
        simp only [Erlang.erlang.«=:=/2», same, Bool.false_eq_true, ite_false,
          Lynx.Except.tryWith_ok] at isIssue
        simp at isIssue
    subst issueModule
    cases severity : Term.mapLookup entries (.atom "severity")
    · simp only [Term.mapLookup, Option.map_eq_none_iff, List.find?_eq_none] at severity
      obtain ⟨key, ⟨value, member⟩, same⟩ := hasSeverity
      have := severity (key, value) member
      simp_all
    rename_i level
    obtain ⟨list, rfl⟩ := proper_shape failOn properList
    obtain ⟨result, found⟩ := listed_ok level list
    simp only [«issues_block_exactly_on_listed_severities:ensures/2»,
      Elixir.GridCodec.Breaking.Policy.«blocking?/2», lookupTwo, lookup, struct, severity,
      Option.toList_some, list_is_list, Lynx.Except.guard_eq, Lynx.Except.tryWith_ok, Term.true,
      Elixir.Enum.«__in__/2», member_listed, found, Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok,
      Erlang.erlang.«=:=/2_self»]
  all_goals simp [«issues_block_exactly_on_listed_severities:requires/2», Term.getMapKeys,
    Erlang.erlang.«is_map_key/2», Term.true] at requires

theorem present (entries : List (Term × Term)) (key : Term)
    (has : Erlang.erlang.«is_map_key/2» key (.map entries) = .ok Term.true) :
    ∃ value, Term.mapLookup entries key = some value := by
  by_cases any : entries.any (fun entry => Term.equalExact (Term.fuel key entry.1) key entry.1) = true
  · obtain ⟨entry, member, hit⟩ := List.any_eq_true.mp any
    cases found : Term.mapLookup entries key
    · simp only [Term.mapLookup, Option.map_eq_none_iff, List.find?_eq_none] at found
      exact absurd hit (found entry member)
    · exact ⟨_, rfl⟩
  · simp only [Bool.not_eq_true] at any
    simp only [Erlang.erlang.«is_map_key/2», any] at has
    simp [Term.true] at has

theorem isKey (key : Term) (entries : List (Term × Term)) :
    Erlang.erlang.«is_map_key/2» key (.map entries) =
      .ok (if (Term.mapLookup entries key).isSome then Term.true else Term.false) := by
  have same : entries.any (fun entry => Term.equalExact (Term.fuel key entry.1) key entry.1) =
      (entries.find? fun entry => Term.equalExact (Term.fuel key entry.1) key entry.1).isSome :=
    Bool.eq_iff_iff.mpr (by rw [List.any_eq_true, List.find?_isSome])
  simp only [Erlang.erlang.«is_map_key/2», Term.mapLookup, Option.isSome_map, same]

theorem default_ok (rule category : Term) : ∃ value, «default/2» rule category = .ok value := by
  unfold «default/2»
  split <;> exact ⟨_, rfl⟩

theorem expected_ok (rule category : Term) (pairs : List (Term × Term)) :
    ∃ value, «expected/3» rule category (.map pairs) = .ok value := by
  simp only [«expected/3», get_map, Lynx.Except.ok_bind]
  split
  · exact default_ok rule category
  · exact default_ok rule category
  · exact ⟨_, rfl⟩

abbrev applyStep (pairs : List (Term × Term)) : Term :=
  .function false "Elixir.GridCodec.Breaking.Policy" "-apply/2-fun-0-" 1 #[.map pairs]

theorem apply_map (depth : Nat) (pairs : List (Term × Term)) (issues : Term)
    (shape : «issues?/1» issues = .ok Term.true) :
    ∃ result,
      Elixir.Enum.«-map/2-lists^map/1-/2» (Dispatcher.ofTable table depth) issues
          (applyStep pairs) = .ok result ∧
        «attached/2» issues (.map pairs) = .ok result := by
  cases issues with
  | nil => exact ⟨.nil, rfl, rfl⟩
  | cons issue rest =>
    cases issue
    case map entries =>
      simp only [«issues?/1», lookup] at shape
      cases struct : Term.mapLookup entries (.atom "__struct__") <;>
        simp only [struct, Option.toList_none, Option.toList_some] at shape
      · simp at shape
      rename_i module
      split at shape
      · rename_i matched
        have isModule : module = .atom "Elixir.GridCodec.Breaking.Issue" := by simpa using matched
        subst isModule
        simp only [isKey] at shape
        cases ruleFound : Term.mapLookup entries (.atom "rule") <;>
          cases categoryFound : Term.mapLookup entries (.atom "category") <;>
          cases levelFound : Term.mapLookup entries (.atom "severity") <;>
          simp [ruleFound, categoryFound, levelFound, Term.true, Term.false] at shape
        rename_i ruleValue categoryValue level
        obtain ⟨tail, tailMap, tailAttached⟩ := apply_map depth pairs rest shape
        obtain ⟨chosen, chose⟩ := expected_ok ruleValue categoryValue pairs
        have updatable : (entries.find? fun entry =>
            Term.equalExact (Term.fuel (.atom "severity") entry.1) (.atom "severity") entry.1).isSome =
              true := by
          have := congrArg Option.isSome levelFound
          simpa [Term.mapLookup, Option.isSome_map] using this
        refine ⟨.cons (.map (Term.mapPut (.atom "severity") chosen entries)) tail, ?_, ?_⟩
        · simp only [Elixir.Enum.«-map/2-lists^map/1-/2»,
            Erlang.program.«Elixir.GridCodec.Breaking.Policy:-apply/2-fun-0-/1».pure,
            Elixir.GridCodec.Breaking.Policy.«-apply/2-fun-0-/2», lookup, ruleFound, categoryFound,
            Option.toList_some, severity, chose, Erlang.erlang.«is_map/1», Lynx.Except.guard_eq,
            Lynx.Except.tryWith_ok, Erlang.maps.«update/3», updatable, tailMap, Lynx.Except.ok_bind,
            Lynx.Except.pure_eq_ok]
          rfl
        · simp only [«attached/2», lookup, struct, ruleFound, categoryFound, Option.toList_some,
            chose, Erlang.erlang.«is_map/1», Lynx.Except.guard_eq, Lynx.Except.tryWith_ok,
            Erlang.maps.«update/3», updatable, tailAttached, Lynx.Except.ok_bind,
            Lynx.Except.pure_eq_ok]
          rfl
      · simp at shape
    all_goals simp [«issues?/1», Term.getMapKeys] at shape
  | _ => simp [«issues?/1»] at shape

theorem applyLaw (depth : Nat) (pairs : List (Term × Term)) (issues : Term)
    (shape : «issues?/1» issues = .ok Term.true) :
    «applying_the_policy_only_sets_severities:ensures/2» (Dispatcher.ofTable table depth) issues
        (.map pairs) = .ok Term.true := by
  obtain ⟨result, mapped, attachedEq⟩ := apply_map depth pairs issues shape
  have listed : Erlang.erlang.«is_list/1» issues = .ok Term.true := by
    cases issues
    case nil => rfl
    case cons => rfl
    all_goals simp [«issues?/1», Term.true] at shape
  simp only [«applying_the_policy_only_sets_severities:ensures/2»,
    Elixir.GridCodec.Breaking.Policy.«apply/2», Elixir.Enum.«map/2», listed, Lynx.Except.guard_eq,
    Lynx.Except.tryWith_ok, Term.true, Lynx.Except.pure_eq_ok, Lynx.Except.ok_bind]
  simp only [applyStep] at mapped
  simp only [mapped, attachedEq, Lynx.Except.ok_bind, Erlang.erlang.«=:=/2_self»]
  rfl

end GridCodecProofs.BreakingPolicy
