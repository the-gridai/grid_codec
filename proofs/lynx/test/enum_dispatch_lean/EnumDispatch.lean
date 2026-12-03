module

public import Elixir.GridCodec.Lynx.EnumDispatchTest
public import Elixir.GridCodec.Types.Enum

@[expose] public section

namespace GridCodecProofs.EnumDispatch

open Lynx
open Elixir.GridCodec.Lynx.EnumDispatchTest
open Elixir.GridCodec.Types.Enum

private def declarations (entries : List (String × Int)) : Term :=
  Term.list (entries.map fun (name, code) => .tuple #[.atom name, .integer code])

private def literalClause (pattern result : Term) : Term :=
  .tuple #[.atom "->", .nil, Term.list [Term.list [pattern], result]]

private def encodeLiterals (entries : List (String × Int)) : List Term :=
  entries.map fun (name, code) => literalClause (.atom name) (.integer code)

private def decodeLiterals (entries : List (String × Int)) : List Term :=
  entries.map fun (name, code) => literalClause (.integer code) (.atom name)

private def encodeClauses (entries : List (String × Int)) : Term := Term.list (encodeLiterals entries)
private def decodeClauses (entries : List (String × Int)) : Term := Term.list (decodeLiterals entries)

private theorem declarationDomain (input : Term) :
    «declarations?/1» input = .ok Term.true → ∃ entries, input = declarations entries := by
  induction input using Term.induct with
  | nil => intro _; exact ⟨[], rfl⟩
  | cons head tail _ ih =>
    intro valid
    rw [«declarations?/1».eq_def] at valid
    cases head with
    | tuple fields =>
      obtain ⟨fields⟩ := fields
      rcases fields with _ | ⟨name, _ | ⟨code, _ | ⟨extra, remaining⟩⟩⟩ <;> simp [Term.true] at valid
      cases name with
      | atom label =>
        cases code with
        | integer number =>
          simp [Erlang.erlang.«is_atom/1», Erlang.erlang.«is_integer/1», Lynx.Except.andAlso,
            Term.true] at valid
          obtain ⟨entries, rfl⟩ := ih valid
          exact ⟨(label, number) :: entries, rfl⟩
        | _ =>
          simp [Erlang.erlang.«is_atom/1», Erlang.erlang.«is_integer/1», Lynx.Except.andAlso,
            Term.true, Term.false] at valid
      | _ =>
        simp [Erlang.erlang.«is_atom/1», Lynx.Except.andAlso, Term.false] at valid
    | _ => simp [Term.true] at valid
  | _ =>
    intro valid
    rw [«declarations?/1».eq_def] at valid
    simp [Term.true] at valid

private theorem generatedEncodeClauses (entries : List (String × Int)) :
    «declaration_clauses/2» (declarations entries) (.atom "encode") = .ok (encodeClauses entries) := by
  induction entries with
  | nil => rw [«declaration_clauses/2».eq_def]; rfl
  | cons entry rest ih =>
    obtain ⟨name, code⟩ := entry
    rw [«declaration_clauses/2».eq_def]
    simp [declarations, encodeClauses, encodeLiterals, literalClause, Term.list] at ih
    simp [declarations, encodeClauses, encodeLiterals, literalClause, Term.list, ih]

private theorem generatedDecodeClauses (entries : List (String × Int)) :
    «declaration_clauses/2» (declarations entries) (.atom "decode") = .ok (decodeClauses entries) := by
  induction entries with
  | nil => rw [«declaration_clauses/2».eq_def]; rfl
  | cons entry rest ih =>
    obtain ⟨name, code⟩ := entry
    rw [«declaration_clauses/2».eq_def]
    simp [declarations, decodeClauses, decodeLiterals, literalClause, Term.list] at ih
    simp [declarations, decodeClauses, decodeLiterals, literalClause, Term.list, ih]

private theorem encodeOrder (entries : List (String × Int)) (key : Term) :
    «run_literal_clauses/2» (encodeClauses entries) key = «declared_code/2» (declarations entries) key := by
  induction entries with
  | nil => rw [«run_literal_clauses/2».eq_def, «declared_code/2».eq_def]; rfl
  | cons entry rest ih =>
    obtain ⟨name, code⟩ := entry
    rw [«run_literal_clauses/2».eq_def, «declared_code/2».eq_def]
    simp [declarations, encodeClauses, encodeLiterals, literalClause, Term.list] at ih
    simp [declarations, encodeClauses, encodeLiterals, literalClause, Term.list, ih]

private theorem decodeOrder (entries : List (String × Int)) (key : Term) :
    «run_literal_clauses/2» (decodeClauses entries) key = «declared_label/2» (declarations entries) key := by
  induction entries with
  | nil => rw [«run_literal_clauses/2».eq_def, «declared_label/2».eq_def]; rfl
  | cons entry rest ih =>
    obtain ⟨name, code⟩ := entry
    rw [«run_literal_clauses/2».eq_def, «declared_label/2».eq_def]
    simp [declarations, decodeClauses, decodeLiterals, literalClause, Term.list] at ih
    simp [declarations, decodeClauses, decodeLiterals, literalClause, Term.list, ih]

private theorem literalRunTotal (entries : List (Term × Term)) (key : Term) :
    ∃ out, «run_literal_clauses/2» (Term.list (entries.map fun e => literalClause e.1 e.2)) key = .ok out := by
  induction entries with
  | nil => exact ⟨.atom "missing", by rw [«run_literal_clauses/2».eq_def]; rfl⟩
  | cons entry rest ih =>
    obtain ⟨pattern, result⟩ := entry
    obtain ⟨out, scan⟩ := ih
    rw [«run_literal_clauses/2».eq_def]
    by_cases accepts : Term.compareExact (Term.fuel key pattern) key pattern = .eq
    · refine ⟨.tuple #[.atom "found", result], ?_⟩
      simp [literalClause, Term.list, Erlang.erlang.«=:=/2», accepts, Term.true]
    · exact ⟨out, by simpa [literalClause, Term.list, Erlang.erlang.«=:=/2», accepts, Term.false] using scan⟩

theorem dispatch (input label code : Term)
    (valid : «enum_generated_clauses_follow_declaration_order:requires/3» input label code = .ok Term.true) :
    «enum_generated_clauses_follow_declaration_order:ensures/3» input label code = .ok Term.true := by
  simp only [«enum_generated_clauses_follow_declaration_order:requires/3», Term.true,
    Lynx.Except.andAlso_eq_true] at valid
  obtain ⟨entries, rfl⟩ := declarationDomain input valid.1.1
  obtain ⟨raw, writeResult⟩ := literalRunTotal
    (entries.map fun e => (Term.atom e.1, Term.integer e.2)) label
  obtain ⟨name, readResult⟩ := literalRunTotal
    (entries.map fun e => (Term.integer e.2, Term.atom e.1)) code
  simp only [List.map_map] at writeResult readResult
  change «run_literal_clauses/2» (encodeClauses entries) label = .ok raw at writeResult
  change «run_literal_clauses/2» (decodeClauses entries) code = .ok name at readResult
  rw [encodeOrder] at writeResult
  rw [decodeOrder] at readResult
  simp [«enum_generated_clauses_follow_declaration_order:ensures/3», «generated_dispatch/3»,
    generatedEncodeClauses, generatedDecodeClauses, encodeOrder, decodeOrder, writeResult, readResult]

private def integerFallback (binding : Term) : Term :=
  let check := .tuple #[.atom "is_integer", .nil, Term.list [binding]]
  let pattern := .tuple #[.atom "when", .nil, Term.list [binding, check]]
  literalClause pattern binding

private def encodeRules (entries : List (String × Int)) (binding : Term) : Term :=
  Term.list (encodeLiterals entries ++ [integerFallback binding])

private def decodeRules (entries : List (String × Int)) (binding : Term) : Term :=
  Term.list (decodeLiterals entries ++ [literalClause binding binding])

private theorem appendTerms (left right : List Term) :
    Erlang.erlang.«++/2» (Term.list left) (Term.list right) = .ok (Term.list (left ++ right)) := by
  induction left with
  | nil => rfl
  | cons head tail ih => simp [Erlang.erlang.«++/2», Term.list, ih]

private theorem referenceRules (entries : List (String × Int)) (binding : Term) :
    «declared_cases/2» (declarations entries) binding =
      .ok (.tuple #[encodeRules entries binding, decodeRules entries binding]) := by
  induction entries with
  | nil => rw [«declared_cases/2».eq_def]; rfl
  | cons entry rest ih =>
    obtain ⟨name, code⟩ := entry
    rw [«declared_cases/2».eq_def]
    simp [declarations, encodeRules, decodeRules, encodeLiterals, decodeLiterals,
      literalClause, Term.list] at ih
    simp [declarations, encodeRules, decodeRules, encodeLiterals, decodeLiterals,
      literalClause, Term.list, ih]

theorem wireCases (input subject null binding : Term)
    (valid : «enum_cases_place_sentinels_before_declarations_and_fallbacks_last:requires/4»
       input subject null binding = .ok Term.true) :
    «enum_cases_place_sentinels_before_declarations_and_fallbacks_last:ensures/4»
      input subject null binding = .ok Term.true := by
  obtain ⟨entries, rfl⟩ := declarationDomain input valid
  have encodedTail : Erlang.erlang.«++/2» (encodeClauses entries)
      (Term.list [integerFallback binding]) = .ok (encodeRules entries binding) :=
    appendTerms _ _
  have decodedTail : Erlang.erlang.«++/2» (decodeClauses entries)
      (Term.list [literalClause binding binding]) = .ok (decodeRules entries binding) :=
    appendTerms _ _
  simp only [«enum_cases_place_sentinels_before_declarations_and_fallbacks_last:ensures/4»,
    «generated_cases/4», «case_reference/4», generatedEncodeClauses, generatedDecodeClauses,
    referenceRules, Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok, «encode_case_ast/4», «decode_case_ast/4»]
  simp [integerFallback, literalClause] at encodedTail decodedTail
  simp [encodedTail, decodedTail]

end GridCodecProofs.EnumDispatch
