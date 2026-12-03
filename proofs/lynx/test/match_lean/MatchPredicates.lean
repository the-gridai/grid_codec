module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.MatchTest

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.MatchPredicates

open Lynx Lynx.Term.Bitstring GridCodecProofs
open Elixir.GridCodec.Lynx.MatchTest
open Elixir.GridCodec.Lynx.OctetMatches

/-- A binary of at least `n + 2` bytes has a prefix of `n` bytes and two more octets. -/
theorem splitAt (bytes : List UInt8) (n : Nat) (long : n + 2 ≤ bytes.length) :
    ∃ head a b rest, head.length = n ∧ bytes = head ++ a :: b :: rest := by
  cases tail : bytes.drop n with
  | nil =>
    have := congrArg List.length tail
    simp at this
    omega
  | cons a more =>
    cases more with
    | nil =>
      have := congrArg List.length tail
      simp at this
      omega
    | cons b rest =>
      refine ⟨bytes.take n, a, b, rest, by simp; omega, ?_⟩
      rw [← tail, List.take_append_drop]

theorem skipHeader (head tail : List UInt8) (size : head.length = 8) :
    matchBinary (.bitstring ⟨(head ++ tail).toArray⟩ 0 (valid_aligned _)) (.integer 8) 8 =
      some (.bitstring ⟨head.toArray⟩ 0 (valid_aligned _),
        .bitstring ⟨tail.toArray⟩ 0 (valid_aligned _)) := by
  have read := matchBinary_byte_prefix head tail
  rw [size] at read
  exact read

theorem restTail (rest : List UInt8) :
    matchTail (.bitstring ⟨rest.toArray⟩ 0 (valid_aligned _)) (.atom "all") 8 = true :=
  matchTail_wireBytes rest

theorem framed (head : List UInt8) (a b : UInt8) (rest : List UInt8) (size : head.length = 8) :
    «framed_predicates_evaluate_the_guard_on_field_values:ensures/1»
      (.bitstring ⟨(head ++ a :: b :: rest).toArray⟩ 0 (valid_aligned _)) = .ok Term.true := by
  have readA := matchInteger_byte a (b :: rest) (valid_aligned _)
  have readB := matchInteger_byte b rest (valid_aligned _)
  simp only [«framed_predicates_evaluate_the_guard_on_field_values:ensures/1», «framed/1»,
    «seven?/1», «above_three?/1», skipHeader head _ size, readA, readB, extract_some, restTail]
  obtain ⟨flag, flagValue⟩ : ∃ flag, «flag_value/1» (.integer b.toNat) = .ok flag := by
    unfold «flag_value/1»
    split <;> exact ⟨_, rfl⟩
  simp only [flagValue, Lynx.Except.ok_bind]
  by_cases null : (a.toNat : Int) = 255
  · have countValue : «count_value/1» (.integer 255) = .ok (.atom "nil") := by
      simp [«count_value/1»]
    simp [null, countValue, Erlang.erlang.«==/2», Erlang.erlang.«>/2», Lynx.Except.andAlso,
      Erlang.erlang.«=:=/2_self»]
  · have countValue : «count_value/1» (.integer a.toNat) = .ok (.integer a.toNat) := by
      unfold «count_value/1»
      split <;> simp_all
    simp [null, countValue, Erlang.erlang.«==/2», Erlang.erlang.«>/2», Lynx.Except.andAlso]

theorem skipNone (tail : List UInt8) :
    matchBinary (.bitstring ⟨tail.toArray⟩ 0 (valid_aligned _)) (.integer 0) 8 =
      some (.bitstring ⟨#[]⟩ 0 (valid_aligned _), .bitstring ⟨tail.toArray⟩ 0 (valid_aligned _)) :=
  matchBinary_byte_prefix [] tail

theorem payload (a b : UInt8) (rest : List UInt8) :
    «payload_predicates_read_from_offset_zero:ensures/1»
      (.bitstring ⟨(a :: b :: rest).toArray⟩ 0 (valid_aligned _)) = .ok Term.true := by
  have readA := matchInteger_byte a (b :: rest) (valid_aligned _)
  have readB := matchInteger_byte b rest (valid_aligned _)
  simp only [«payload_predicates_read_from_offset_zero:ensures/1», «payload/1»,
    «payload_seven?/1», skipNone, readA, readB, extract_some, restTail]
  obtain ⟨flag, flagValue⟩ : ∃ flag, «flag_value/1» (.integer b.toNat) = .ok flag := by
    unfold «flag_value/1»
    split <;> exact ⟨_, rfl⟩
  simp only [flagValue, Lynx.Except.ok_bind]
  by_cases null : (a.toNat : Int) = 255
  · have countValue : «count_value/1» (.integer 255) = .ok (.atom "nil") := by
      simp [«count_value/1»]
    simp [null, countValue, Erlang.erlang.«==/2», Erlang.erlang.«=:=/2_self»]
  · have countValue : «count_value/1» (.integer a.toNat) = .ok (.integer a.toNat) := by
      unfold «count_value/1»
      split <;> simp_all
    simp [null, countValue, Erlang.erlang.«==/2»]

theorem skipCount (head : List UInt8) (a : UInt8) (tail : List UInt8) (size : head.length = 8) :
    matchBinary (.bitstring ⟨(head ++ a :: tail).toArray⟩ 0 (valid_aligned _)) (.integer 9) 8 =
      some (.bitstring ⟨(head ++ [a]).toArray⟩ 0 (valid_aligned _),
        .bitstring ⟨tail.toArray⟩ 0 (valid_aligned _)) := by
  have read := matchBinary_byte_prefix (head ++ [a]) tail
  simp only [List.length_append, size, List.length_singleton, List.append_assoc,
    List.singleton_append] at read
  exact read

theorem selector (head : List UInt8) (a b : UInt8) (rest : List UInt8) (size : head.length = 8)
    (valid : «selectors_return_the_bound_fields:requires/1»
      (.bitstring ⟨(head ++ a :: b :: rest).toArray⟩ 0 (valid_aligned _)) = .ok Term.true) :
    «selectors_return_the_bound_fields:ensures/1»
      (.bitstring ⟨(head ++ a :: b :: rest).toArray⟩ 0 (valid_aligned _)) = .ok Term.true := by
  have readA := matchInteger_byte a (b :: rest) (valid_aligned _)
  have readB := matchInteger_byte b rest (valid_aligned _)
  by_cases null : (a.toNat : Int) = 255
  · obtain ⟨flag, flagValue⟩ : ∃ flag, «flag_value/1» (.integer b.toNat) = .ok flag := by
      unfold «flag_value/1»
      split <;> exact ⟨_, rfl⟩
    have countValue : «count_value/1» (.integer 255) = .ok (.atom "nil") := by
      simp [«count_value/1»]
    simp [«selectors_return_the_bound_fields:requires/1», «framed/1», skipHeader head _ size,
      readA, readB, extract_some, restTail, flagValue, null, countValue, Erlang.erlang.«element/2»,
      Erlang.erlang.«/=/2»] at valid
  · have countValue : «count_value/1» (.integer a.toNat) = .ok (.integer a.toNat) := by
      unfold «count_value/1»
      split <;> simp_all
    simp only [«selectors_return_the_bound_fields:ensures/1», «framed/1», «enabled_count/1»,
      «selected/1», skipHeader head _ size, skipCount head a (b :: rest) size, readA, readB,
      extract_some, restTail, countValue, Lynx.Except.ok_bind]
    rcases (by omega : (b.toNat : Int) = 0 ∨ (b.toNat : Int) = 255 ∨
        ((b.toNat : Int) ≠ 0 ∧ (b.toNat : Int) ≠ 255)) with zero | absent | ⟨nonzero, present⟩
    · have flagValue : «flag_value/1» (.integer 0) = .ok (.atom "false") := by
        simp [«flag_value/1»]
      simp [zero, null, flagValue, Erlang.erlang.«==/2», Lynx.Except.andAlso,
        Erlang.erlang.«=:=/2_self»]
    · have flagValue : «flag_value/1» (.integer 255) = .ok (.atom "nil") := by
        simp [«flag_value/1»]
      simp [absent, null, flagValue, Erlang.erlang.«==/2», Lynx.Except.andAlso,
        Erlang.erlang.«=:=/2_self»]
    · have flagValue : «flag_value/1» (.integer b.toNat) = .ok (.atom "true") := by
        unfold «flag_value/1»
        split <;> simp_all
      simp [null, flagValue, Erlang.erlang.«==/2», Lynx.Except.andAlso]
      split
      next same => exact absurd (Lynx.Term.integer.inj same) nonzero
      next same => exact absurd (Lynx.Term.integer.inj same) present
      next =>
        simp [Erlang.erlang.«band/2»]
        by_cases odd : (a.toNat : Int) % 2 = 1 <;> simp [odd, Erlang.erlang.«=:=/2_self»]

end GridCodecProofs.MatchPredicates
