module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.DispatchTest

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.Dispatch

open Lynx

/-- Two integer pairs are exactly equal when both components are. -/
theorem pairExact (s t a b : Int) :
    Term.compareExact (Term.fuel (.tuple #[.integer s, .integer t]) (.tuple #[.integer a, .integer b]))
      (.tuple #[.integer s, .integer t]) (.tuple #[.integer a, .integer b]) = .eq ↔ s = a ∧ t = b := by
  rw [Term.compareExact_step]
  simp [Term.Compare.compareStep, List.compareLex, Term.compareExact_integers]
  rcases Int.lt_trichotomy s a with first | first | first
  · have : compare s a = .lt := Int.compare_eq_lt.mpr first
    simp [this]; omega
  · subst first
    rcases Int.lt_trichotomy t b with second | second | second
    · have : compare t b = .lt := Int.compare_eq_lt.mpr second
      simp [this]; omega
    · subst second; simp
    · have : compare t b = .gt := Int.compare_eq_gt.mpr second
      simp [this]; omega
  · have : compare s a = .gt := Int.compare_eq_gt.mpr first
    simp [this]; omega

open Lynx.Term.Bitstring GridCodecProofs

/-- Decoding a header with an unregistered pair reports an unknown message. -/
theorem rejectsUnknown (dispatch : Dispatcher) (h0 h1 h2 h3 h4 h5 h6 h7 : UInt8) (rest : List UInt8)
    (unknown : ¬ ((h4.toNat : Int) + 256 * h5.toNat = 113 ∧ (h2.toNat : Int) + 256 * h3.toNat = 506) ∧
      ¬ ((h4.toNat : Int) + 256 * h5.toNat = 0 ∧ (h2.toNat : Int) + 256 * h3.toNat = 4661)) :
    Elixir.GridCodec.Lynx.OctetDispatch.«decode/1» dispatch
      (wireBytes (h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest)) =
      .ok (.tuple #[.atom "error", .atom "unknown_message"]) := by
  have r1 := matchInteger_wireLE16 h0 h1 (h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest)
  have r2 := matchInteger_wireLE16 h2 h3 (h4 :: h5 :: h6 :: h7 :: rest)
  have r3 := matchInteger_wireLE16 h4 h5 (h6 :: h7 :: rest)
  have r4 := matchInteger_wireLE16 h6 h7 rest
  have tail := matchTail_wireBytes rest
  simp only [wireBytes] at r1 r2 r3 r4 tail ⊢
  simp [Elixir.GridCodec.Lynx.OctetDispatch.«decode/1», Elixir.GridCodec.Header.«decode/1»,
    r1, r2, r3, r4, tail, extract_some, Elixir.Map.«get/3», Elixir.Map.«get/2», Term.getMapKeys,
    pairExact, unknown]
  done

theorem geTrue {a b : Int} (h : b ≤ a) : (compare a b).isGE = true := by
  cases order : compare a b
  · have := Int.compare_eq_lt.mp order
    omega
  · rfl
  · rfl

open Elixir.GridCodec.Lynx.DispatchTest in
theorem ensuresUnknown (dispatch : Dispatcher) (h0 h1 h2 h3 h4 h5 h6 h7 : UInt8) (rest : List UInt8)
    (unknown : ¬ ((h4.toNat : Int) + 256 * h5.toNat = 113 ∧ (h2.toNat : Int) + 256 * h3.toNat = 506) ∧
      ¬ ((h4.toNat : Int) + 256 * h5.toNat = 0 ∧ (h2.toNat : Int) + 256 * h3.toNat = 4661)) :
    «unknown_pairs_are_rejected:ensures/1» dispatch
      (wireBytes (h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest)) = .ok Term.true := by
  simp [«unknown_pairs_are_rejected:ensures/1»,
    rejectsUnknown dispatch h0 h1 h2 h3 h4 h5 h6 h7 rest unknown, Erlang.erlang.«=:=/2_self»]

open Elixir.GridCodec.Lynx.DispatchTest in
theorem unknownLaw (wire : Term)
    (requires : «unknown_pairs_are_rejected:requires/1» wire = .ok Term.true) :
    ∃ bound : Nat, ∀ depth : Nat, bound ≤ depth →
      Lynx.apply «unknown_pairs_are_rejected:ensures/1» [] depth wire = .ok Term.true := by
  refine ⟨0, fun depth _ => ?_⟩
  cases wire <;>
    simp [«unknown_pairs_are_rejected:requires/1», Erlang.erlang.«is_binary/1»,
      Lynx.Except.andAlso] at requires
  rename_i storage last valid
  by_cases aligned : last = 0
  case neg => simp [aligned] at requires
  subst last
  rcases storage with ⟨⟨bytes⟩⟩
  by_cases short : bytes.length < 8
  · have : (bytes.length : Int) < 8 := by omega
    simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size,
      Int.compare_eq_lt.mpr this] at requires
  have long : 8 ≤ bytes.length := by omega
  match bytes, long with
  | h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest, _ =>
    have b0 := matchInteger_byte h0 (h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
    have b1 := matchInteger_byte h1 (h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
    have r2 := matchInteger_wireLE16 h2 h3 (h4 :: h5 :: h6 :: h7 :: rest)
    have r3 := matchInteger_wireLE16 h4 h5 (h6 :: h7 :: rest)
    have tail := matchTail_wireBytes (h6 :: h7 :: rest)
    simp only [wireBytes] at r2 r3 tail
    have ge := geTrue (a := (rest.length : Int) + 1 + 1 + 1 + 1 + 1 + 1 + 1 + 1) (b := 8) (by omega)
    simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size, «unknown?/1», «key/1»,
      b0, b1, r2, r3, tail, extract_some, ge] at requires
    have unknown : ¬ ((h4.toNat : Int) + 256 * h5.toNat = 113 ∧ (h2.toNat : Int) + 256 * h3.toNat = 506) ∧
        ¬ ((h4.toNat : Int) + 256 * h5.toNat = 0 ∧ (h2.toNat : Int) + 256 * h3.toNat = 4661) := by
      have found (module : String) : Erlang.erlang.«=:=/2» (.tuple #[.atom "ok", .atom module])
          (.atom "error") = .ok (.atom "false") := by rfl
      refine ⟨fun ⟨first, second⟩ => ?_, fun ⟨first, second⟩ => ?_⟩ <;>
        simp [first, second, «registered/2», found] at requires
    simp only [Lynx.apply]
    exact ensuresUnknown _ h0 h1 h2 h3 h4 h5 h6 h7 rest unknown

/-- A registered pair with a header version above the codec's is rejected. -/
theorem rejectsNewer (dispatch : Dispatcher) (h0 h1 h2 h3 h4 h5 h6 h7 : UInt8) (rest : List UInt8)
    (known : ((h4.toNat : Int) + 256 * h5.toNat = 113 ∧ (h2.toNat : Int) + 256 * h3.toNat = 506) ∨
      ((h4.toNat : Int) + 256 * h5.toNat = 0 ∧ (h2.toNat : Int) + 256 * h3.toNat = 4661))
    (newer : 1 < (h6.toNat : Int) + 256 * h7.toNat) :
    Elixir.GridCodec.Lynx.OctetDispatch.«decode/1» dispatch
      (wireBytes (h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest)) =
      .ok (.tuple #[.atom "error", .tuple #[.atom "version_too_new",
        .integer ((h6.toNat : Int) + 256 * h7.toNat), .integer 1]]) := by
  have r1 := matchInteger_wireLE16 h0 h1 (h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest)
  have r2 := matchInteger_wireLE16 h2 h3 (h4 :: h5 :: h6 :: h7 :: rest)
  have r3 := matchInteger_wireLE16 h4 h5 (h6 :: h7 :: rest)
  have r4 := matchInteger_wireLE16 h6 h7 rest
  have tail := matchTail_wireBytes rest
  have above : compare ((h6.toNat : Int) + 256 * h7.toNat) 1 = .gt := Int.compare_eq_gt.mpr newer
  simp only [wireBytes] at r1 r2 r3 r4 tail ⊢
  rcases known with ⟨first, second⟩ | ⟨first, second⟩ <;>
    simp [Elixir.GridCodec.Lynx.OctetDispatch.«decode/1», Elixir.GridCodec.Header.«decode/1»,
      r1, r2, r3, r4, tail, extract_some, Elixir.Map.«get/3», Elixir.Map.«get/2», Term.getMapKeys,
      pairExact, first, second, above, newer]
  all_goals done

open Elixir.GridCodec.Lynx.DispatchTest in
theorem ensuresNewer (dispatch : Dispatcher) (h0 h1 h2 h3 h4 h5 h6 h7 : UInt8) (rest : List UInt8)
    (known : ((h4.toNat : Int) + 256 * h5.toNat = 113 ∧ (h2.toNat : Int) + 256 * h3.toNat = 506) ∨
      ((h4.toNat : Int) + 256 * h5.toNat = 0 ∧ (h2.toNat : Int) + 256 * h3.toNat = 4661))
    (newer : 1 < (h6.toNat : Int) + 256 * h7.toNat) :
    «newer_versions_are_rejected:ensures/1» dispatch
      (wireBytes (h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest)) = .ok Term.true := by
  have b0 := matchInteger_byte h0 (h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
  have b1 := matchInteger_byte h1 (h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
  have b2 := matchInteger_byte h2 (h3 :: h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
  have b3 := matchInteger_byte h3 (h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
  have b4 := matchInteger_byte h4 (h5 :: h6 :: h7 :: rest) (valid_aligned _)
  have b5 := matchInteger_byte h5 (h6 :: h7 :: rest) (valid_aligned _)
  have r4 := matchInteger_wireLE16 h6 h7 rest
  have tail := matchTail_wireBytes rest
  simp only [wireBytes] at r4 tail
  simp only [«newer_versions_are_rejected:ensures/1»,
    rejectsNewer dispatch h0 h1 h2 h3 h4 h5 h6 h7 rest known newer]
  simp [wireBytes, «version/1», b0, b1, b2, b3, b4, b5, r4, tail, extract_some,
    Erlang.erlang.«=:=/2_self»]

open Elixir.GridCodec.Lynx.DispatchTest in
theorem newerLaw (wire : Term)
    (requires : «newer_versions_are_rejected:requires/1» wire = .ok Term.true) :
    ∃ bound : Nat, ∀ depth : Nat, bound ≤ depth →
      Lynx.apply «newer_versions_are_rejected:ensures/1» [] depth wire = .ok Term.true := by
  refine ⟨0, fun depth _ => ?_⟩
  cases wire <;>
    simp [«newer_versions_are_rejected:requires/1», Erlang.erlang.«is_binary/1»,
      Lynx.Except.andAlso] at requires
  rename_i storage last valid
  by_cases aligned : last = 0
  case neg => simp [aligned] at requires
  subst last
  rcases storage with ⟨⟨bytes⟩⟩
  by_cases short : bytes.length < 8
  · have : (bytes.length : Int) < 8 := by omega
    simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size,
      Int.compare_eq_lt.mpr this] at requires
  have long : 8 ≤ bytes.length := by omega
  match bytes, long with
  | h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest, _ =>
    have b0 := matchInteger_byte h0 (h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
    have b1 := matchInteger_byte h1 (h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
    have b2 := matchInteger_byte h2 (h3 :: h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
    have b3 := matchInteger_byte h3 (h4 :: h5 :: h6 :: h7 :: rest) (valid_aligned _)
    have b4 := matchInteger_byte h4 (h5 :: h6 :: h7 :: rest) (valid_aligned _)
    have b5 := matchInteger_byte h5 (h6 :: h7 :: rest) (valid_aligned _)
    have r2 := matchInteger_wireLE16 h2 h3 (h4 :: h5 :: h6 :: h7 :: rest)
    have r3 := matchInteger_wireLE16 h4 h5 (h6 :: h7 :: rest)
    have r4 := matchInteger_wireLE16 h6 h7 rest
    have tailKey := matchTail_wireBytes (h6 :: h7 :: rest)
    have tail := matchTail_wireBytes rest
    simp only [wireBytes] at r2 r3 r4 tailKey tail
    have ge := geTrue (a := (rest.length : Int) + 1 + 1 + 1 + 1 + 1 + 1 + 1 + 1) (b := 8) (by omega)
    simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size, «newer?/1», «key/1»,
      «version/1», b0, b1, b2, b3, b4, b5, r2, r3, r4, tailKey, tail, extract_some, ge] at requires
    have found (module : String) : Erlang.erlang.«=/=/2» (.tuple #[.atom "ok", .atom module])
        (.atom "error") = .ok (.atom "true") := by rfl
    have same : Erlang.erlang.«=/=/2» (.atom "error") (.atom "error") = .ok (.atom "false") := by rfl
    simp only [«registered/2»] at requires
    have newer : 1 < (h6.toNat : Int) + 256 * h7.toNat := by
      by_cases older : 1 < (h6.toNat : Int) + 256 * h7.toNat
      · exact older
      · exfalso
        split at requires <;> simp [found, same, Lynx.Except.andAlso, older] at requires
    have known : ((h4.toNat : Int) + 256 * h5.toNat = 113 ∧ (h2.toNat : Int) + 256 * h3.toNat = 506) ∨
        ((h4.toNat : Int) + 256 * h5.toNat = 0 ∧ (h2.toNat : Int) + 256 * h3.toNat = 4661) := by
      split at requires
      · rename_i schema template
        injection schema with schema
        injection template with template
        exact .inr ⟨schema, template⟩
      · rename_i schema template
        injection schema with schema
        injection template with template
        exact .inl ⟨schema, template⟩
      · simp [same, Lynx.Except.andAlso] at requires
    simp only [Lynx.apply]
    exact ensuresNewer _ h0 h1 h2 h3 h4 h5 h6 h7 rest known newer

end GridCodecProofs.Dispatch
