module

public import GridCodecProofs
public import Elixir.GridCodec.Group
public import Elixir.GridCodec.Lynx.FixedGroupWalkTest
public import Erlang.program

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.FixedGroupWalk

open Lynx GridCodecProofs

private def payload (bytes : List UInt8) : Term :=
  .map [(.atom "payload", wireBytes bytes)]

private def windows (observe : List UInt8 → Term) (wire : List UInt8) (width offset : Nat) :
    Nat → List Term
  | 0 => []
  | count + 1 =>
    observe ((wire.drop offset).take width) :: windows observe wire width (offset + width) count

private theorem reverseOnto (input tail : List Term) :
    Erlang.lists.«reverse/2» (Term.list input) (Term.list tail) =
      .ok (Term.list (input.reverse ++ tail)) := by
  induction input generalizing tail with
  | nil => rfl
  | cons head rest ih =>
    simp only [Erlang.lists.«reverse/2», List.reverse_cons, List.append_assoc,
      List.singleton_append]
    exact ih (head :: tail)

private theorem reverseList (input : List Term) :
    Erlang.lists.«reverse/1» (Term.list input) = .ok (Term.list input.reverse) := by
  rcases input with _ | ⟨a, _ | ⟨b, _ | ⟨c, rest⟩⟩⟩
  all_goals first | rfl | skip
  change Erlang.lists.«reverse/2» (Term.list (c :: rest)) (Term.list [b, a]) = _
  simpa only [List.reverse_cons, List.append_assoc, List.cons_append, List.nil_append] using
    reverseOnto (c :: rest) [b, a]

private abbrev fixture := Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference/4»

private abbrev decoder : Term :=
  .function false "Elixir.GridCodec.Lynx.FixedGroupWalkTest" "observe" 1 #[]

private def fitted (null : List UInt8) (width : Nat) (entry : List UInt8) : List UInt8 :=
  if width < null.length then entry ++ null.drop width else entry.take null.length

private theorem segmentBytes (bytes : List UInt8) :
    Term.Bitstring.binarySegment (wireBytes bytes) (.atom "all") 8 = .ok (wireBytes bytes) :=
  Term.Bitstring.binarySegment_aligned _

private theorem appendBytes (left right : List UInt8) :
    Term.Bitstring.append (wireBytes left) (wireBytes right) = .ok (wireBytes (left ++ right)) :=
  Term.Bitstring.append_bytes left right

private theorem fit_implementation (entry null : List UInt8) (width : Nat) (entryLen : entry.length = width) :
    Elixir.GridCodec.Group.«fit_entry/4» (wireBytes entry)
        (.integer width) (.integer null.length) (wireBytes null) =
      .ok (wireBytes (fitted null width entry)) := by
  by_cases pad : width < null.length
  · have padding := binaryPart_wireBytes null width (null.length - width) (by omega)
    have suffixLen : (null.drop width).length = null.length - width := List.length_drop
    rw [← suffixLen, List.take_length, suffixLen] at padding
    have difference : ((null.length - width : Nat) : Int) = (null.length : Int) - width := by omega
    rw [difference] at padding
    simp [Elixir.GridCodec.Group.«fit_entry/4», Elixir.GridCodec.Group.«pad_entry/4»,
      Erlang.erlang.«is_integer/1», fitted, pad, Nat.not_le.mpr pad, padding, segmentBytes,
      appendBytes, Except.bind]
  · by_cases trim : null.length < width
    · have trimmed := binaryPart_wireBytes entry 0 null.length (by simp only [Nat.zero_add, entryLen]; omega)
      simp only [Int.natCast_zero, List.drop_zero] at trimmed
      simp [Elixir.GridCodec.Group.«fit_entry/4», Erlang.erlang.«is_integer/1»,
        fitted, pad, trim, trimmed]
    · have same : null.length = entry.length := by omega
      simp [Elixir.GridCodec.Group.«fit_entry/4», Erlang.erlang.«is_integer/1»,
        fitted, same, ← entryLen]

private theorem fit_reference (entry null : List UInt8) (width : Nat) (entryLen : entry.length = width) :
    Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference_fit/3»
        (wireBytes entry) (.integer width) (wireBytes null) =
      .ok (wireBytes (fitted null width entry)) := by
  by_cases pad : width < null.length
  · have split := matchBinary_wireBytes null width (by omega)
    simp [Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference_fit/3», fitted, pad, byteSize_wireBytes,
      split, Term.Bitstring.extract_some, matchTail_wireBytes, segmentBytes, appendBytes, Except.bind]
  · have split := matchBinary_wireBytes entry null.length (by omega)
    simp [Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference_fit/3», fitted, pad, byteSize_wireBytes,
      split, Term.Bitstring.extract_some, matchTail_wireBytes]

private theorem reference_order (wire : List UInt8) (width count offset : Nat)
    (fits : offset + count * width ≤ wire.length) :
    fixture (wireBytes wire) (.integer width) (.integer count) (.integer offset) =
      .ok (Term.list (windows payload wire width offset count)) := by
  induction count generalizing offset with
  | zero => rw [fixture, Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference/4».eq_def]; rfl
  | succ count ih =>
    have room : offset + width ≤ wire.length := by simp [Nat.succ_mul] at fits; omega
    have remaining : offset + width + count * width ≤ wire.length := by
      simp [Nat.succ_mul] at fits; omega
    rw [fixture, Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference/4».eq_def]
    change (do
      let entry ← Erlang.erlang.«binary_part/3» (wireBytes wire) (.integer offset) (.integer width)
      let previous ← Erlang.erlang.«-/2» (.integer ((count + 1 : Nat) : Int)) (.integer 1)
      let next ← Erlang.erlang.«+/2» (.integer offset) (.integer width)
      let entries ← fixture (wireBytes wire) (.integer width) previous next
      pure (Term.cons (.map [(.atom "payload", entry)]) entries)) = _
    simp only [binaryPart_wireBytes wire offset width room, Erlang.erlang.«-/2»,
      Erlang.erlang.«+/2», Int.natCast_succ, Int.add_sub_cancel, ← Int.natCast_add, Lynx.Except.ok_bind,
      ih (offset + width) remaining, windows, Term.list, payload, Lynx.Except.pure_eq_ok]

private abbrev referenceVersioned := Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference_versioned/5»

private theorem reference_versioned_order (wire null : List UInt8) (width count offset : Nat)
    (fits : offset + count * width ≤ wire.length) :
    referenceVersioned (wireBytes wire) (.integer width) (.integer count) (.integer offset)
        (wireBytes null) =
      .ok (Term.list (windows (fun entry => payload (fitted null width entry)) wire width offset count)) := by
  induction count generalizing offset with
  | zero =>
    rw [referenceVersioned, Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference_versioned/5».eq_def]
    rfl
  | succ count ih =>
    have room : offset + width ≤ wire.length := by simp [Nat.succ_mul] at fits; omega
    have remaining : offset + width + count * width ≤ wire.length := by
      simp [Nat.succ_mul] at fits; omega
    have entryLen : ((wire.drop offset).take width).length = width := by
      simp only [List.length_take, List.length_drop]; omega
    rw [referenceVersioned, Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference_versioned/5».eq_def]
    change (do
      let entry ← Erlang.erlang.«binary_part/3» (wireBytes wire) (.integer offset) (.integer width)
      let read ← Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference_fit/3»
        entry (.integer width) (wireBytes null)
      let previous ← Erlang.erlang.«-/2» (.integer ((count + 1 : Nat) : Int)) (.integer 1)
      let next ← Erlang.erlang.«+/2» (.integer offset) (.integer width)
      let entries ← referenceVersioned (wireBytes wire) (.integer width) previous next (wireBytes null)
      pure (Term.cons (.map [(.atom "payload", read)]) entries)) = _
    simp only [binaryPart_wireBytes wire offset width room, fit_reference _ null width entryLen,
      Erlang.erlang.«-/2», Erlang.erlang.«+/2», Int.natCast_succ, Int.add_sub_cancel,
      ← Int.natCast_add, Lynx.Except.ok_bind, ih (offset + width) remaining, windows, Term.list,
      payload, Lynx.Except.pure_eq_ok]

private theorem walk_slices (walk : List UInt8 → List Term → Except Exception Term)
    (observe : List UInt8 → Term) (wire : List UInt8) (width count offset : Nat) (acc : List Term)
    (fits : offset + count * width ≤ wire.length)
    (empty : ∀ acc, walk [] acc = .ok (Term.list acc.reverse))
    (step : ∀ head tail acc, head.length = width →
      walk (head ++ tail) acc = walk tail (observe head :: acc)) :
    walk ((wire.drop offset).take (count * width)) acc =
      .ok (Term.list (acc.reverse ++ windows observe wire width offset count)) := by
  induction count generalizing offset acc with
  | zero => simp only [Nat.zero_mul, List.take_zero, windows, List.append_nil, empty]
  | succ count ih =>
    let data := (wire.drop offset).take ((count + 1) * width)
    have dataLen : data.length = (count + 1) * width := by
      simp only [data, List.length_take, List.length_drop]; omega
    have fieldFits : width ≤ data.length := by rw [dataLen, Nat.succ_mul]; omega
    have head : data.take width = (wire.drop offset).take width := by
      simp only [data, List.take_take, Nat.min_eq_left (show width ≤ (count + 1) * width by omega)]
    have rest : data.drop width = (wire.drop (offset + width)).take (count * width) := by
      simp only [data, List.drop_take, List.drop_drop, Nat.succ_mul, Nat.add_sub_cancel]
    have remaining : offset + width + count * width ≤ wire.length := by
      simp [Nat.succ_mul] at fits; omega
    have headLen : (data.take width).length = width := by simp [List.length_take, fieldFits]
    change walk data acc = _
    calc
      walk data acc = walk (data.take width ++ data.drop width) acc := by rw [List.take_append_drop]
      _ = walk (data.drop width) (observe (data.take width) :: acc) := step _ _ _ headLen
      _ = _ := by
        rw [head, rest, ih (offset + width) _ remaining]
        simp only [List.reverse_cons, List.append_assoc, List.singleton_append, windows]

private theorem sequential_order (dispatch : Dispatcher) (callback : Term) (observe : List UInt8 → Term)
    (wire : List UInt8) (width count offset : Nat) (acc : List Term)
    (positive : 0 < width) (fits : offset + count * width ≤ wire.length)
    (decodes : ∀ bytes, bytes.length = width →
      dispatch.pure callback #[wireBytes bytes] = .ok (.tuple #[.atom "ok", observe bytes])) :
    Elixir.GridCodec.Group.«decode_all_sequential/4» dispatch
        (wireBytes ((wire.drop offset).take (count * width))) (.integer width) callback (Term.list acc) =
      .ok (Term.list (acc.reverse ++ windows observe wire width offset count)) := by
  apply walk_slices (fun bytes acc => Elixir.GridCodec.Group.«decode_all_sequential/4»
    dispatch (wireBytes bytes) (.integer width) callback (Term.list acc)) observe wire width count
    offset acc fits
  · intro acc
    rw [Elixir.GridCodec.Group.«decode_all_sequential/4».eq_def]
    exact reverseList acc
  · intro head tail acc headLen
    cases head with
    | nil => simp at headLen; omega
    | cons byte bytes =>
      rw [Elixir.GridCodec.Group.«decode_all_sequential/4».eq_def]
      simp only [wireBytes, List.cons_append]
      have split :
          Term.Bitstring.matchBinary (.bitstring ⟨⟨byte :: (bytes ++ tail)⟩⟩ 0
            (Term.Bitstring.valid_aligned _)) (.integer width) 8 =
          some (wireBytes (byte :: bytes), wireBytes tail) := by
        simpa only [headLen, wireBytes, List.cons_append] using
          matchBinary_byte_prefix (byte :: bytes) tail
      rw [split]
      simp only [Term.Bitstring.extract_some, matchTail_wireBytes,
        decodes (byte :: bytes) headLen, Lynx.Except.ok_bind]
      rfl

private theorem versioned_order (dispatch : Dispatcher) (callback : Term) (observe : List UInt8 → Term)
    (wire null : List UInt8) (width count offset : Nat) (acc : List Term)
    (positive : 0 < width) (fits : offset + count * width ≤ wire.length)
    (decodes : ∀ bytes, bytes.length = width →
      dispatch.pure callback #[wireBytes (fitted null width bytes)] =
        .ok (.tuple #[.atom "ok", observe (fitted null width bytes)])) :
    Elixir.GridCodec.Group.«decode_all_versioned/6» dispatch
        (wireBytes ((wire.drop offset).take (count * width))) (.integer width)
        (.integer null.length) (wireBytes null) callback (Term.list acc) =
      .ok (Term.list (acc.reverse ++
        windows (fun entry => observe (fitted null width entry)) wire width offset count)) := by
  apply walk_slices (fun bytes acc => Elixir.GridCodec.Group.«decode_all_versioned/6»
    dispatch (wireBytes bytes) (.integer width) (.integer null.length) (wireBytes null)
      callback (Term.list acc)) (fun entry => observe (fitted null width entry)) wire width count
    offset acc fits
  · intro acc
    rw [Elixir.GridCodec.Group.«decode_all_versioned/6».eq_def]
    exact reverseList acc
  · intro head tail acc headLen
    cases head with
    | nil => simp at headLen; omega
    | cons byte bytes =>
      rw [Elixir.GridCodec.Group.«decode_all_versioned/6».eq_def]
      simp only [wireBytes, List.cons_append]
      have split :
          Term.Bitstring.matchBinary (.bitstring ⟨⟨byte :: (bytes ++ tail)⟩⟩ 0
            (Term.Bitstring.valid_aligned _)) (.integer width) 8 =
          some (wireBytes (byte :: bytes), wireBytes tail) := by
        simpa only [headLen, wireBytes, List.cons_append] using
          matchBinary_byte_prefix (byte :: bytes) tail
      rw [split]
      have fit := fit_implementation (byte :: bytes) null width headLen
      change Elixir.GridCodec.Group.«fit_entry/4» (wireBytes (byte :: bytes))
        (.integer width) (.integer null.length)
        (.bitstring ⟨null.toArray⟩ 0 (Term.Bitstring.valid_aligned _)) = _ at fit
      simp only [Term.Bitstring.extract_some, matchTail_wireBytes, fit,
        decodes (byte :: bytes) headLen, Lynx.Except.ok_bind]
      rfl

private theorem eager_result (depth : Nat) (wire : List UInt8) (width count offset : Nat)
    (validWidth : 0 < width ∨ count = 0) (fits : offset + count * width ≤ wire.length) :
    Elixir.GridCodec.Lynx.FixedGroupWalkTest.«decode/4»
        (Dispatcher.ofTable Erlang.program.fun_table depth)
        (wireBytes wire) (.integer width) (.integer count) (.integer offset) =
      .ok (Term.list (windows payload wire width offset count)) := by
  cases count with
  | zero => rfl
  | succ count =>
    have positive : 0 < width := by omega
    have selection := binaryPart_wireBytes wire offset ((count + 1) * width) fits
    rw [Int.natCast_mul] at selection
    simp only [Elixir.GridCodec.Lynx.FixedGroupWalkTest.«decode/4»,
      Elixir.GridCodec.Group.«to_list/1», Lynx.Except.pure_eq_ok, Lynx.Except.ok_bind,
      Term.getMapKeys]
    change (do
      let data ← Erlang.erlang.«binary_part/3» (wireBytes wire) (.integer offset)
        (.integer (((count + 1 : Nat) : Int) * (width : Int)))
      Elixir.GridCodec.Group.«decode_all_sequential/4»
        (Dispatcher.ofTable Erlang.program.fun_table depth) data (.integer width) decoder .nil) = _
    rw [selection, Lynx.Except.ok_bind]
    apply sequential_order _ _ payload wire width (count + 1) offset [] positive fits
    intro bytes _
    rw [Erlang.program.«Elixir.GridCodec.Lynx.FixedGroupWalkTest:observe/1».pure]
    rfl

theorem eager_order (depth : Nat) (wire : List UInt8) (width count offset : Nat)
    (validWidth : 0 < width ∨ count = 0) (fits : offset + count * width ≤ wire.length) :
    (do
      let actual ← Elixir.GridCodec.Lynx.FixedGroupWalkTest.«decode/4»
        (Dispatcher.ofTable Erlang.program.fun_table depth)
        (wireBytes wire) (.integer width) (.integer count) (.integer offset)
      let expected ← Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference/4»
        (wireBytes wire) (.integer width) (.integer count) (.integer offset)
      Erlang.erlang.«=:=/2» actual expected) = .ok Term.true := by
  simp only [eager_result depth wire width count offset validWidth fits,
    reference_order wire width count offset fits, Lynx.Except.ok_bind, Erlang.erlang.«=:=/2_self»]

private theorem eager_versioned_result (depth : Nat) (wire null : List UInt8) (width count offset : Nat)
    (batch : Term) (validWidth : 0 < width ∨ count = 0) (fits : offset + count * width ≤ wire.length)
    (allowed : batch = .atom "nil" ∨ null.length ≠ width) :
    Elixir.GridCodec.Lynx.FixedGroupWalkTest.«decode_versioned/6»
        (Dispatcher.ofTable Erlang.program.fun_table depth)
        (wireBytes wire) (.integer width) (.integer count) (.integer offset) (wireBytes null)
        batch =
      .ok (Term.list (windows (fun entry => payload (fitted null width entry)) wire width offset count)) := by
  cases count with
  | zero =>
    simp only [Elixir.GridCodec.Lynx.FixedGroupWalkTest.«decode_versioned/6», byteSize_wireBytes,
      Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
    rfl
  | succ count =>
    let dispatch := Dispatcher.ofTable Erlang.program.fun_table depth
    have positive : 0 < width := by omega
    have selection := binaryPart_wireBytes wire offset ((count + 1) * width) fits
    rw [Int.natCast_mul] at selection
    simp only [Elixir.GridCodec.Lynx.FixedGroupWalkTest.«decode_versioned/6», byteSize_wireBytes,
      Elixir.GridCodec.Group.«to_list/1», Lynx.Except.pure_eq_ok, Lynx.Except.ok_bind,
      Term.getMapKeys]
    let selected := Erlang.erlang.«binary_part/3» (wireBytes wire) (.integer offset)
      (.integer (((count + 1 : Nat) : Int) * (width : Int)))
    change Lynx.Except.guard (Erlang.erlang.«/=/2» (.integer null.length) (.integer width))
      (fun _ => selected >>= fun data =>
        Elixir.GridCodec.Group.«decode_all_versioned/6» dispatch data (.integer width)
          (.integer null.length) (wireBytes null) decoder .nil)
      (fun _ => Lynx.Except.guard (Erlang.erlang.«is_function/2» batch (.integer 2))
        (fun _ => selected >>= fun data => dispatch.pure batch #[data, .nil])
        (fun _ => selected >>= fun data =>
          Elixir.GridCodec.Group.«decode_all_sequential/4» dispatch data (.integer width)
            decoder .nil)) = _
    rw [Erlang.erlang.«/=/2_integers»]
    by_cases same : null.length = width
    · have absent := allowed.resolve_right (fun different => different same)
      subst batch
      have sameInt : (null.length : Int) = (width : Int) := by exact_mod_cast same
      simp only [sameInt, ↓reduceIte, Lynx.Except.guard_eq, Lynx.Except.tryWith_ok, Term.false,
        selected, selection, Lynx.Except.ok_bind, Erlang.erlang.«is_function/2»]
      apply sequential_order dispatch decoder (fun entry => payload (fitted null width entry))
        wire width (count + 1) offset [] positive fits
      intro entry entryLen
      have unchanged : fitted null width entry = entry := by simp [fitted, same, ← entryLen]
      rw [unchanged, Erlang.program.«Elixir.GridCodec.Lynx.FixedGroupWalkTest:observe/1».pure]
      rfl
    · have different : (null.length : Int) ≠ (width : Int) := by exact_mod_cast same
      simp only [different, ↓reduceIte, Lynx.Except.guard_eq, Lynx.Except.tryWith_ok, Term.true,
        selected, selection, Lynx.Except.ok_bind]
      apply versioned_order _ _ payload wire null width (count + 1) offset [] positive fits
      intro entry _
      rw [Erlang.program.«Elixir.GridCodec.Lynx.FixedGroupWalkTest:observe/1».pure]
      rfl

theorem eager_versioned_order (depth : Nat) (wire null : List UInt8) (width count offset : Nat)
    (batch : Term) (validWidth : 0 < width ∨ count = 0) (fits : offset + count * width ≤ wire.length)
    (allowed : batch = .atom "nil" ∨ null.length ≠ width) :
    (do
      let actual ← Elixir.GridCodec.Lynx.FixedGroupWalkTest.«decode_versioned/6»
        (Dispatcher.ofTable Erlang.program.fun_table depth)
        (wireBytes wire) (.integer width) (.integer count) (.integer offset) (wireBytes null) batch
      let expected ← Elixir.GridCodec.Lynx.FixedGroupWalkTest.«reference_versioned/5»
        (wireBytes wire) (.integer width) (.integer count) (.integer offset) (wireBytes null)
      Erlang.erlang.«=:=/2» actual expected) = .ok Term.true := by
  simp only [eager_versioned_result depth wire null width count offset batch validWidth fits allowed,
    reference_versioned_order wire null width count offset fits, Lynx.Except.ok_bind,
    Erlang.erlang.«=:=/2_self»]

end GridCodecProofs.FixedGroupWalk
