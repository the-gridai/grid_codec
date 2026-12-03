module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.CompareTest

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.Compare

open Lynx Lynx.Term.Bitstring GridCodecProofs
open Elixir.GridCodec.Lynx.CompareTest

/-- `==` and `/=` on the three ordering atoms. -/
theorem orderings :
    Erlang.erlang.«==/2» (.atom "eq") (.atom "lt") = .ok Term.false ∧
    Erlang.erlang.«==/2» (.atom "eq") (.atom "gt") = .ok Term.false ∧
    Erlang.erlang.«==/2» (.atom "lt") (.atom "eq") = .ok Term.false ∧
    Erlang.erlang.«==/2» (.atom "lt") (.atom "gt") = .ok Term.false ∧
    Erlang.erlang.«==/2» (.atom "gt") (.atom "eq") = .ok Term.false ∧
    Erlang.erlang.«==/2» (.atom "gt") (.atom "lt") = .ok Term.false ∧
    Erlang.erlang.«/=/2» (.atom "eq") (.atom "eq") = .ok Term.false ∧
    Erlang.erlang.«/=/2» (.atom "lt") (.atom "lt") = .ok Term.false ∧
    Erlang.erlang.«/=/2» (.atom "gt") (.atom "gt") = .ok Term.false ∧
    Erlang.erlang.«/=/2» (.atom "eq") (.atom "lt") = .ok Term.true ∧
    Erlang.erlang.«/=/2» (.atom "eq") (.atom "gt") = .ok Term.true ∧
    Erlang.erlang.«/=/2» (.atom "lt") (.atom "eq") = .ok Term.true ∧
    Erlang.erlang.«/=/2» (.atom "lt") (.atom "gt") = .ok Term.true ∧
    Erlang.erlang.«/=/2» (.atom "gt") (.atom "eq") = .ok Term.true ∧
    Erlang.erlang.«/=/2» (.atom "gt") (.atom "lt") = .ok Term.true := by
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;> rfl

/-- The generated u8 reader at offset 0. -/
theorem readCount (a : UInt8) (rest : List UInt8) :
    Elixir.GridCodec.Types.U8.«get_value/3» (wireBytes (a :: rest)) (.integer 0) (.atom "little") =
      .ok (if (a.toNat : Int) = 255 then .atom "nil" else .integer a.toNat) := by
  have readA := matchInteger_byte a rest (valid_aligned _)
  have skip : matchBinary (.bitstring ⟨(a :: rest).toArray⟩ 0 (valid_aligned _)) (.integer 0) 8 =
      some (.bitstring ⟨#[]⟩ 0 (valid_aligned _),
        .bitstring ⟨(a :: rest).toArray⟩ 0 (valid_aligned _)) :=
    matchBinary_byte_prefix [] (a :: rest)
  have tail := matchTail_wireBytes rest
  dsimp only [wireBytes] at tail ⊢
  by_cases null : (a.toNat : Int) = 255 <;>
    simp [Elixir.GridCodec.Types.U8.«get_value/3», readA, skip, tail, extract_some, null]

/-- The reference reader of the first octet. -/
theorem referenceCount (a : UInt8) (rest : List UInt8) :
    «count/1» (wireBytes (a :: rest)) =
      .ok (if (a.toNat : Int) = 255 then .atom "nil" else .integer a.toNat) := by
  have readA := matchInteger_byte a rest (valid_aligned _)
  have tail := matchTail_wireBytes rest
  dsimp only [wireBytes] at tail ⊢
  by_cases null : (a.toNat : Int) = 255 <;>
    simp [«count/1», «count_value/1», readA, tail, extract_some, null]

theorem binary (dispatch : Dispatcher)
    (plain : Erlang.erlang.«function_exported/3» (m := Except Exception) dispatch
      (.atom "Elixir.GridCodec.Types.U8") (.atom "compare_values") (.integer 2) = .ok Term.false)
    (a : UInt8) (rest : List UInt8) (b : UInt8) (more : List UInt8) :
    «binary_comparison_reads_both_fields:ensures/2» dispatch (wireBytes (a :: rest))
      (wireBytes (b :: more)) = .ok Term.true := by
  have intIsNotNil (n : Int) : Erlang.erlang.«==/2» (.integer n) (.atom "nil") = .ok Term.false := by
    rfl
  simp only [«binary_comparison_reads_both_fields:ensures/2», «against_binary/3», readCount,
    referenceCount]
  by_cases left : (a.toNat : Int) = 255 <;> by_cases right : (b.toNat : Int) = 255 <;>
    simp [left, right, «order/2», «holds/2», Elixir.GridCodec.«compare_values/4»,
      Elixir.GridCodec.Type.«compare/3», plain, intIsNotNil, orderings, Lynx.Except.andAlso,
      Erlang.erlang.«=:=/2_self»]
  all_goals
    rcases Nat.lt_trichotomy a.toNat b.toNat with less | same | above
    · have differ : (a.toNat : Int) ≠ b.toNat := by omega
      simp [less, differ, orderings, Erlang.erlang.«=:=/2_self»]
    · simp [same, orderings, Erlang.erlang.«=:=/2_self»]
    · have differ : (a.toNat : Int) ≠ b.toNat := by omega
      have notLess : ¬ a.toNat < b.toNat := by omega
      simp [notLess, differ, orderings, Erlang.erlang.«=:=/2_self»]

theorem value (dispatch : Dispatcher)
    (plain : Erlang.erlang.«function_exported/3» (m := Except Exception) dispatch
      (.atom "Elixir.GridCodec.Types.U8") (.atom "compare_values") (.integer 2) = .ok Term.false)
    (a : UInt8) (rest : List UInt8) (value : Term)
    (domain : value = .atom "nil" ∨ ∃ x : Int, value = .integer x) :
    «value_comparison_orders_null_first:ensures/2» dispatch (wireBytes (a :: rest)) value =
      .ok Term.true := by
  have readA := matchInteger_byte a rest (valid_aligned _)
  have skip : matchBinary (.bitstring ⟨(a :: rest).toArray⟩ 0 (valid_aligned _)) (.integer 0) 8 =
      some (.bitstring ⟨#[]⟩ 0 (valid_aligned _),
        .bitstring ⟨(a :: rest).toArray⟩ 0 (valid_aligned _)) :=
    matchBinary_byte_prefix [] (a :: rest)
  have tail := matchTail_wireBytes rest
  have intIsNotNil (n : Int) : Erlang.erlang.«==/2» (.integer n) (.atom "nil") = .ok Term.false := by
    rfl
  dsimp only [wireBytes] at tail ⊢
  rcases domain with rfl | ⟨x, rfl⟩ <;> by_cases null : (a.toNat : Int) = 255 <;>
    simp [«value_comparison_orders_null_first:ensures/2», «against_value/3», «count/1»,
      «count_value/1», «order/2», «holds/2», Elixir.GridCodec.Types.U8.«get_value/3»,
      Elixir.GridCodec.«compare_values/4», Elixir.GridCodec.Type.«compare/3», readA, skip, tail,
      extract_some, null, plain, intIsNotNil, orderings, Lynx.Except.andAlso,
      Erlang.erlang.«=:=/2_self»]
  all_goals
    rcases Int.lt_trichotomy (a.toNat : Int) x with less | same | more
    · have differ : (a.toNat : Int) ≠ x := by omega
      simp [less, differ, orderings, Erlang.erlang.«=:=/2_self»]
    · simp [same, orderings, Erlang.erlang.«=:=/2_self»]
    · have differ : (a.toNat : Int) ≠ x := by omega
      have notLess : ¬ (a.toNat : Int) < x := by omega
      simp [notLess, differ, orderings, Erlang.erlang.«=:=/2_self»]

end GridCodecProofs.Compare
