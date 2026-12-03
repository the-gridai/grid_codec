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

/-- The generated clause guard accepts a binary that holds every field read. -/
theorem sizeGuard (bytes : List UInt8) (n : Int) (long : n ≤ bytes.length) :
    (Lynx.Except.andAlso
        (Erlang.erlang.«is_binary/1» (.bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _))) do
      let size ← Erlang.erlang.«byte_size/1» (.bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _))
      Erlang.erlang.«>=/2» size (Lynx.Term.integer n)) = .ok Term.true := by
  have : ¬ (bytes.length : Int) < n := by omega
  simp [Erlang.erlang.«is_binary/1», Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2»,
    Lynx.Except.andAlso, ByteArray.size, Int.compare_eq_lt, this]

/-- The generated clause guard rejects a binary too short for the fields read. -/
theorem sizeGuardShort (bytes : List UInt8) (n : Int) (short : (bytes.length : Int) < n) :
    (Lynx.Except.andAlso
        (Erlang.erlang.«is_binary/1» (.bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _))) do
      let size ← Erlang.erlang.«byte_size/1» (.bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _))
      Erlang.erlang.«>=/2» size (Lynx.Term.integer n)) = .ok Term.false := by
  simp [Erlang.erlang.«is_binary/1», Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2»,
    Lynx.Except.andAlso, ByteArray.size, Int.compare_eq_lt, short]

theorem nilIsNotSeven :
    Erlang.erlang.«==/2» (.atom "nil") (.integer 7) = .ok (.atom "false") := by
  rfl

theorem framed (head : List UInt8) (a b : UInt8) (rest : List UInt8) (size : head.length = 8) :
    «framed_predicates_evaluate_the_guard_on_field_values:ensures/1»
      (.bitstring ⟨(head ++ a :: b :: rest).toArray⟩ 0 (valid_aligned _)) = .ok Term.true := by
  have readA := matchInteger_byte a (b :: rest) (valid_aligned _)
  have readB := matchInteger_byte b rest (valid_aligned _)
  have long := sizeGuard (head ++ a :: b :: rest) 9 (by simp [size]; omega)
  simp only [«framed_predicates_evaluate_the_guard_on_field_values:ensures/1», «framed/1»,
    «seven?/1», «above_three?/1», long, Lynx.Except.guard_ok, skipHeader head _ size, readA, readB,
    extract_some, restTail]
  obtain ⟨flag, flagValue⟩ : ∃ flag, «flag_value/1» (.integer b.toNat) = .ok flag := by
    unfold «flag_value/1»
    split <;> exact ⟨_, rfl⟩
  simp only [flagValue, Lynx.Except.ok_bind]
  by_cases null : (a.toNat : Int) = 255
  · have countValue : «count_value/1» (.integer 255) = .ok (.atom "nil") := by
      simp [«count_value/1»]
    simp [null, countValue, nilIsNotSeven, Erlang.erlang.«/=/2», Lynx.Except.andAlso,
      Erlang.erlang.«=:=/2_self»]
  · have countValue : «count_value/1» (.integer a.toNat) = .ok (.integer a.toNat) := by
      unfold «count_value/1»
      split <;> simp_all
    simp [null, countValue, Erlang.erlang.«==/2», Erlang.erlang.«>/2», Erlang.erlang.«/=/2»,
      Lynx.Except.andAlso]

theorem skipNone (tail : List UInt8) :
    matchBinary (.bitstring ⟨tail.toArray⟩ 0 (valid_aligned _)) (.integer 0) 8 =
      some (.bitstring ⟨#[]⟩ 0 (valid_aligned _), .bitstring ⟨tail.toArray⟩ 0 (valid_aligned _)) :=
  matchBinary_byte_prefix [] tail

theorem payload (bytes : List UInt8) :
    «payload_predicates_read_from_offset_zero:ensures/1»
      (.bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _)) = .ok Term.true := by
  cases bytes with
  | nil =>
    have short := sizeGuardShort [] 1 (by simp)
    simp [«payload_predicates_read_from_offset_zero:ensures/1», «payload/1», «payload_seven?/1»,
      short, matchInteger_byte_nil, nilIsNotSeven,
      Erlang.erlang.«=:=/2_self»]
  | cons a rest =>
    have readA := matchInteger_byte a rest (valid_aligned _)
    have long := sizeGuard (a :: rest) 1 (by simp; omega)
    simp only [«payload_predicates_read_from_offset_zero:ensures/1», «payload/1»,
      «payload_seven?/1», long, Lynx.Except.guard_ok, skipNone, readA, extract_some, restTail]
    by_cases null : (a.toNat : Int) = 255
    · have countValue : «count_value/1» (.integer 255) = .ok (.atom "nil") := by
        simp [«count_value/1»]
      simp [null, countValue, nilIsNotSeven, Erlang.erlang.«/=/2», Lynx.Except.andAlso,
        Erlang.erlang.«=:=/2_self»]
    · have countValue : «count_value/1» (.integer a.toNat) = .ok (.integer a.toNat) := by
        unfold «count_value/1»
        split <;> simp_all
      simp [null, countValue, Erlang.erlang.«==/2», Erlang.erlang.«/=/2», Lynx.Except.andAlso]

theorem skipCount (head : List UInt8) (a : UInt8) (tail : List UInt8) (size : head.length = 8) :
    matchBinary (.bitstring ⟨(head ++ a :: tail).toArray⟩ 0 (valid_aligned _)) (.integer 9) 8 =
      some (.bitstring ⟨(head ++ [a]).toArray⟩ 0 (valid_aligned _),
        .bitstring ⟨tail.toArray⟩ 0 (valid_aligned _)) := by
  have read := matchBinary_byte_prefix (head ++ [a]) tail
  simp only [List.length_append, size, List.length_singleton, List.append_assoc,
    List.singleton_append] at read
  exact read

theorem selector (head : List UInt8) (a b : UInt8) (rest : List UInt8) (size : head.length = 8) :
    «selectors_return_the_bound_fields:ensures/1»
      (.bitstring ⟨(head ++ a :: b :: rest).toArray⟩ 0 (valid_aligned _)) = .ok Term.true := by
  have readA := matchInteger_byte a (b :: rest) (valid_aligned _)
  have readB := matchInteger_byte b rest (valid_aligned _)
  have long := sizeGuard (head ++ a :: b :: rest) 10 (by simp [size]; omega)
  simp only [«selectors_return_the_bound_fields:ensures/1», «framed/1», «enabled_count/1»,
    «selected/1», long, Lynx.Except.guard_ok, skipHeader head _ size,
    skipCount head a (b :: rest) size, readA, readB, extract_some, restTail]
  have flagZero : «flag_value/1» (.integer 0) = .ok (.atom "false") := by simp [«flag_value/1»]
  have flagNull : «flag_value/1» (.integer 255) = .ok (.atom "nil") := by simp [«flag_value/1»]
  rcases (by omega : (b.toNat : Int) = 0 ∨ (b.toNat : Int) = 255 ∨
      ((b.toNat : Int) ≠ 0 ∧ (b.toNat : Int) ≠ 255)) with zero | absent | ⟨nonzero, present⟩
  · by_cases null : (a.toNat : Int) = 255
    · have countValue : «count_value/1» (.integer 255) = .ok (.atom "nil") := by
        simp [«count_value/1»]
      simp [zero, null, flagZero, countValue, Erlang.erlang.«==/2», Erlang.erlang.«/=/2»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»]
    · have countValue : «count_value/1» (.integer a.toNat) = .ok (.integer a.toNat) := by
        unfold «count_value/1»
        split <;> simp_all
      simp [zero, null, flagZero, countValue, Erlang.erlang.«==/2», Erlang.erlang.«/=/2»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»]
  · by_cases null : (a.toNat : Int) = 255
    · have countValue : «count_value/1» (.integer 255) = .ok (.atom "nil") := by
        simp [«count_value/1»]
      simp [absent, null, flagNull, countValue, Erlang.erlang.«==/2», Erlang.erlang.«/=/2»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»]
    · have countValue : «count_value/1» (.integer a.toNat) = .ok (.integer a.toNat) := by
        unfold «count_value/1»
        split <;> simp_all
      simp [absent, null, flagNull, countValue, Erlang.erlang.«==/2», Erlang.erlang.«/=/2»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»]
  · have flagValue : «flag_value/1» (.integer b.toNat) = .ok (.atom "true") := by
      unfold «flag_value/1»
      split <;> simp_all
    by_cases null : (a.toNat : Int) = 255
    · have countValue : «count_value/1» (.integer 255) = .ok (.atom "nil") := by
        simp [«count_value/1»]
      simp [null, flagValue, countValue, Erlang.erlang.«==/2», Erlang.erlang.«/=/2»,
        Lynx.Except.andAlso]
      split
      next same => exact absurd (Lynx.Term.integer.inj same) nonzero
      next same => exact absurd (Lynx.Term.integer.inj same) present
      next => simp [Erlang.erlang.«=:=/2_self»]
    · have countValue : «count_value/1» (.integer a.toNat) = .ok (.integer a.toNat) := by
        unfold «count_value/1»
        split <;> simp_all
      simp [null, flagValue, countValue, Erlang.erlang.«==/2», Erlang.erlang.«/=/2»,
        Lynx.Except.andAlso]
      split
      next same => exact absurd (Lynx.Term.integer.inj same) nonzero
      next same => exact absurd (Lynx.Term.integer.inj same) present
      next =>
        simp [Erlang.erlang.«band/2»]
        by_cases odd : (a.toNat : Int) % 2 = 1 <;> simp [odd, Erlang.erlang.«=:=/2_self»]

/-- Terms that are not binaries, or are too short for the fields read, never match. -/
theorem shortPredicates (wire : Term)
    (requires : «predicates_reject_terms_too_short_for_their_fields:requires/1» wire = .ok Term.true) :
    «predicates_reject_terms_too_short_for_their_fields:ensures/1» wire = .ok Term.true := by
  cases wire
  case bitstring storage last valid =>
    by_cases aligned : last = 0
    · subst last
      simp_all [«predicates_reject_terms_too_short_for_their_fields:requires/1»,
        «predicates_reject_terms_too_short_for_their_fields:ensures/1», «seven?/1», «above_three?/1», Erlang.erlang.«is_binary/1»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»,
        Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», Erlang.erlang.«</2»]
    · simp_all [«predicates_reject_terms_too_short_for_their_fields:requires/1»,
        «predicates_reject_terms_too_short_for_their_fields:ensures/1», «seven?/1», «above_three?/1», Erlang.erlang.«is_binary/1»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»]
  all_goals simp_all [«predicates_reject_terms_too_short_for_their_fields:requires/1»,
        «predicates_reject_terms_too_short_for_their_fields:ensures/1», «seven?/1», «above_three?/1», Erlang.erlang.«is_binary/1»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»]

theorem shortSelector (wire : Term)
    (requires : «selectors_reject_terms_too_short_for_their_fields:requires/1» wire = .ok Term.true) :
    «selectors_reject_terms_too_short_for_their_fields:ensures/1» wire = .ok Term.true := by
  cases wire
  case bitstring storage last valid =>
    by_cases aligned : last = 0
    · subst last
      simp_all [«selectors_reject_terms_too_short_for_their_fields:requires/1»,
        «selectors_reject_terms_too_short_for_their_fields:ensures/1», «enabled_count/1», Erlang.erlang.«is_binary/1»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»,
        Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», Erlang.erlang.«</2»]
    · simp_all [«selectors_reject_terms_too_short_for_their_fields:requires/1»,
        «selectors_reject_terms_too_short_for_their_fields:ensures/1», «enabled_count/1», Erlang.erlang.«is_binary/1»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»]
  all_goals simp_all [«selectors_reject_terms_too_short_for_their_fields:requires/1»,
        «selectors_reject_terms_too_short_for_their_fields:ensures/1», «enabled_count/1», Erlang.erlang.«is_binary/1»,
        Lynx.Except.andAlso, Erlang.erlang.«=:=/2_self»]

end GridCodecProofs.MatchPredicates
