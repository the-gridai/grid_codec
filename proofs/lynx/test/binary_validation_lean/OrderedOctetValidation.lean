module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.BinaryValidationTest

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.OrderedOctetValidation

open Lynx Term.Bitstring
open Elixir.GridCodec.Lynx
open BinaryValidationTest OrderedOctets

private theorem octet (value : Term)
    (integral : Erlang.erlang.«is_integer/1» value = .ok Term.true)
    (low : Erlang.erlang.«>=/2» value (.integer 0) = .ok Term.true)
    (high : Erlang.erlang.«=</2» value (.integer 255) = .ok Term.true) :
    ∃ b : UInt8, value = .integer b.toNat := by
  cases value <;> simp [Erlang.erlang.«is_integer/1», Term.true, Term.false] at integral
  rename_i n
  have lo : 0 ≤ n := by simpa [Term.true, Term.false] using low
  have hi : n ≤ 255 := by simpa [Term.true, Term.false] using high
  have fit : n.toNat < 256 := by omega
  refine ⟨UInt8.ofNat n.toNat, ?_⟩
  rw [UInt8.toNat_ofNat', show n.toNat % 256 = n.toNat from Nat.mod_eq_of_lt fit,
    Int.toNat_of_nonneg lo]

private theorem termBytes (value : Term) (binary : Erlang.erlang.«is_binary/1» value = .ok Term.true) :
    ∃ bytes, value = wireBytes bytes := by
  cases value <;> simp [Erlang.erlang.«is_binary/1», Term.true, Term.false] at binary
  rename_i storage tail _
  by_cases aligned : tail = 0
  · subst tail
    rcases storage with ⟨⟨bytes⟩⟩
    exact ⟨bytes, rfl⟩
  · simp [aligned] at binary

def bareOpts : Term := Term.list [.tuple #[.atom "header", .atom "false"]]

private theorem bareOption :
    Elixir.Keyword.«get/3» bareOpts (.atom "header") (.atom "true") = .ok (.atom "false") := rfl

private theorem bareHeaderMeta :
    Elixir.Keyword.«get/2» bareOpts (.atom "__gridcodec_header__") = .ok (.atom "nil") := rfl

private theorem preserveValidationResult (result : Except Exception Term) :
    (do
      let value ← result
      match value with
      | .atom "ok" => pure (.atom "ok")
      | other => pure other) = result := by
  cases result with
  | error => rfl
  | ok value =>
    cases value <;> try rfl
    rename_i atom
    by_cases same : atom = "ok" <;> simp [same]

theorem agrees (lower upper suffix : Term)
    (domain : «cross_field_comparison_agrees_for_every_octet_pair_and_suffix:requires/3»
      lower upper suffix = .ok Term.true) :
    «cross_field_comparison_agrees_for_every_octet_pair_and_suffix:ensures/3»
      lower upper suffix = .ok Term.true := by
  simp only [«cross_field_comparison_agrees_for_every_octet_pair_and_suffix:requires/3», Term.true,
    Lynx.Except.andAlso_eq_true] at domain
  obtain ⟨⟨⟨⟨⟨⟨lowerInt, lowerLow⟩, lowerHigh⟩, upperInt⟩, upperLow⟩, upperHigh⟩, binary⟩ := domain
  obtain ⟨a, rfl⟩ := octet lower lowerInt lowerLow lowerHigh
  obtain ⟨b, rfl⟩ := octet upper upperInt upperLow upperHigh
  obtain ⟨tail, rfl⟩ := termBytes suffix binary
  have aHigh : (a.toNat : Int) ≤ 255 := by simpa [Term.true, Term.false] using lowerHigh
  have bHigh : (b.toNat : Int) ≤ 255 := by simpa [Term.true, Term.false] using upperHigh
  have aSegment : integerSegment (.integer a.toNat) (.integer 8) 1 false =
      .ok (wireBytes [a]) := integerSegment_byte a
  have bSegment : integerSegment (.integer b.toNat) (.integer 8) 1 false =
      .ok (wireBytes [b]) := integerSegment_byte b
  have fullTail : binarySegment (wireBytes tail) (.atom "all") 8 = .ok (wireBytes tail) :=
    binarySegment_aligned _
  have join (byte : UInt8) (rest : List UInt8) :
      append (wireBytes [byte]) (wireBytes rest) = .ok (wireBytes (byte :: rest)) :=
    append_bytes [byte] rest
  have skipZero : matchBinary (wireBytes (a :: b :: tail)) (.integer 0) 8 =
      some (wireBytes [], wireBytes (a :: b :: tail)) := matchBinary_byte_prefix [] _
  have skipOne : matchBinary (wireBytes (a :: b :: tail)) (.integer 1) 8 =
      some (wireBytes [a], wireBytes (b :: tail)) := matchBinary_byte_prefix [a] _
  have readLower : matchInteger (wireBytes (a :: b :: tail)) (.integer 8) 1 false false =
      some (.integer a.toNat, wireBytes (b :: tail)) := matchInteger_byte a (b :: tail) _
  have readUpper : matchInteger (wireBytes (b :: tail)) (.integer 8) 1 false false =
      some (.integer b.toNat, wireBytes tail) := matchInteger_byte b tail _
  have fit : (2 : Int) ≤ (tail.length : Int) + 1 + 1 := by omega
  have prepare : «__prepare_validation_binary__/2» (wireBytes (a :: b :: tail)) (.atom "false") =
      .ok (.tuple #[.atom "ok", wireBytes (a :: b :: tail)]) := by
    simp [«__prepare_validation_binary__/2», byteSize_wireBytes, fit, Term.true]
  have bytesValid : «validate_binary/2» (wireBytes (a :: b :: tail)) bareOpts =
      (do let errors ← «__collect_binary_validation_errors__/1» (wireBytes (a :: b :: tail));
          «__validation_error_result__/1» errors) := by
    unfold «validate_binary/2»
    simp only [wireBytes] at prepare ⊢
    simp [bareOption, bareHeaderMeta, Term.getMapKeys, prepare]
    cases «__collect_binary_validation_errors__/1»
      (.bitstring ⟨(a :: b :: tail).toArray⟩ 0 (valid_aligned _))
    all_goals first | rfl | (simp only [Lynx.Except.ok_bind]; exact preserveValidationResult _)
  have checked := bytesValid
  dsimp only [bareOpts] at checked
  simp only [«cross_field_comparison_agrees_for_every_octet_pair_and_suffix:ensures/3»,
    aSegment, bSegment, fullTail, join, Except.bind, Lynx.Except.ok_bind, checked]
  by_cases aNull : (a.toNat : Int) = 255 <;> by_cases bNull : (b.toNat : Int) = 255 <;>
    by_cases ordered : (a.toNat : Int) ≤ (b.toNat : Int)
  all_goals
    simp [«decoded/1», «expectation/2», «observed/1», «validate_struct/1», «__validate__/1»,
      «__collect_type_validation_errors__/1», «__collect_validator_errors__/1»,
      «__collect_binary_validation_errors__/1», «__validation_error_result__/1»,
      skipZero, skipOne, readLower, readUpper, matchTail_wireBytes, extract_some, Term.getMapKeys,
      Erlang.erlang.«map_get/2», Erlang.erlang.«is_integer/1», Erlang.erlang.«==/2»,
      Term.equal_eq_decide, Term.true, Term.false,
      Elixir.GridCodec.ValidationError.«invariant_failed/4», aNull, bNull, ordered, aHigh, bHigh]

  all_goals rfl

theorem rejectsShort (input : Term)
    (domain : «binary_validation_rejects_every_short_comparison_payload:requires/1» input = .ok Term.true) :
    «binary_validation_rejects_every_short_comparison_payload:ensures/1» input = .ok Term.true := by
  simp only [«binary_validation_rejects_every_short_comparison_payload:requires/1»,
    Term.true, Lynx.Except.andAlso_eq_true] at domain
  obtain ⟨bytes, rfl⟩ := termBytes input domain.1
  have count := domain.2
  have short : ¬ (2 : Int) ≤ (bytes.length : Int) := by
    simp [byteSize_wireBytes, Term.false] at count
    omega
  have prep : «__prepare_validation_binary__/2» (wireBytes bytes) (.atom "false") =
      .ok (.tuple #[.atom "error", .atom "invalid_binary"]) := by
    simp [«__prepare_validation_binary__/2», byteSize_wireBytes, short, Term.false]
  have reject : «validate_binary/2» (wireBytes bytes) bareOpts =
      .ok (.tuple #[.atom "error", .atom "invalid_binary"]) := by
    unfold «validate_binary/2»
    simp only [wireBytes] at prep ⊢
    simp [bareOption, bareHeaderMeta, Term.getMapKeys, prep]
  dsimp only [bareOpts] at reject
  simp [«binary_validation_rejects_every_short_comparison_payload:ensures/1», reject]

def oldHeader : List UInt8 := [1, 0, 250, 1, 113, 0, 1, 0]

private theorem oldGate (payload : List UInt8) :
    ∃ entries, Elixir.GridCodec.Header.«decode_for/4» (wireBytes (oldHeader ++ payload))
      (.integer 506) (.integer 113) (.integer 1) =
      .ok (.tuple #[.atom "ok", .map entries, wireBytes payload]) ∧
      ∀ q, Term.mapLookup entries q = Term.mapLookup (headerBindings 1 506 113 1) q := by
  have count : ¬ ((oldHeader ++ payload).length : Int) < 8 := by
    simp only [oldHeader, List.length_append, List.length_cons, List.length_nil, Int.natCast_add]
    omega
  obtain ⟨entries, decoded, fields⟩ : ∃ entries,
      Elixir.GridCodec.Header.«decode/1» (wireBytes (oldHeader ++ payload)) =
        .ok (.tuple #[.atom "ok", .map entries, wireBytes payload]) ∧
      ∀ q, Term.mapLookup entries q = Term.mapLookup (headerBindings 1 506 113 1) q :=
    ⟨_, by
      simp [oldHeader, Elixir.GridCodec.Header.«decode/1», matchInteger_wireLE16,
        matchTail_wireBytes, extract_some]
      rfl, by simp only [headerBindings]; map_lookups⟩
  have keys := keysOf _ _ fields
  exact ⟨entries, by
    simp [Elixir.GridCodec.Header.«decode_for/4», decoded, ↓keys, headerBindings, Term.getMapKeys],
    fields⟩

private theorem prepOld (a : UInt8) (tail : List UInt8) :
    «__prepare_validation_binary__/2» (wireBytes (oldHeader ++ (a :: tail))) (.atom "true") =
      .ok (.tuple #[.atom "ok", wireBytes [a, 255]]) := by
  have full : ¬ ((tail.length : Int) + 1) < 1 := by omega
  have first : Erlang.erlang.«binary_part/3» (wireBytes (a :: tail)) (.integer 0) (.integer 1) =
      .ok (wireBytes [a]) := by
    have part := binaryPart_wireBytes (a :: tail) 0 1 (by simp)
    exact part
  have last : Erlang.erlang.«binary_part/3» (wireBytes [255, 255]) (.integer 1) (.integer 1) =
      .ok (wireBytes [255]) := rfl
  have segment (bytes : List UInt8) :
      binarySegment (wireBytes bytes) (.atom "all") 8 = .ok (wireBytes bytes) := binarySegment_aligned _
  have join : append (wireBytes [a]) (wireBytes [255]) = .ok (wireBytes [a, 255]) :=
    append_bytes [a] [255]
  have lastLiteral : Erlang.erlang.«binary_part/3»
      (.bitstring ⟨#[255, 255]⟩ 0 (valid_aligned _)) (.integer 1) (.integer 1) =
      .ok (wireBytes [255]) := last
  obtain ⟨entries, gate, fields⟩ := oldGate (a :: tail)
  have keys := keysOf _ _ fields
  simp [«__prepare_validation_binary__/2», «__prepare_validation_payload__/2», gate, ↓keys,
    headerBindings, byteSize_wireBytes, full, Term.false, Term.true, Term.getMapKeys, first, lastLiteral, segment, join, Except.bind]

private theorem acceptsPadded (a : UInt8) :
    «__collect_binary_validation_errors__/1» (wireBytes [a, 255]) = .ok .nil := by
  have skipZero : matchBinary (wireBytes [a, 255]) (.integer 0) 8 =
      some (wireBytes [], wireBytes [a, 255]) := matchBinary_byte_prefix [] _
  have skipOne : matchBinary (wireBytes [a, 255]) (.integer 1) 8 =
      some (wireBytes [a], wireBytes [255]) := matchBinary_byte_prefix [a] _
  have readLower : matchInteger (wireBytes [a, 255]) (.integer 8) 1 false false =
      some (.integer a.toNat, wireBytes [255]) := matchInteger_byte a [255] _
  have readUpper : matchInteger (wireBytes [255]) (.integer 8) 1 false false =
      some (.integer 255, wireBytes []) := matchInteger_byte 255 [] _
  by_cases isNull : (a.toNat : Int) = 255 <;>
    simp [«__collect_binary_validation_errors__/1», skipZero, skipOne, readLower, readUpper,
      matchTail_wireBytes, extract_some, isNull, Erlang.erlang.«==/2», Term.equal_eq_decide,
      Term.true, Term.false]

theorem olderBlock (lower suffix : Term)
    (domain : «binary_validation_pads_missing_writer_fields_independently_of_suffix:requires/2»
      lower suffix = .ok Term.true) :
    «binary_validation_pads_missing_writer_fields_independently_of_suffix:ensures/2»
      lower suffix = .ok Term.true := by
  simp only [«binary_validation_pads_missing_writer_fields_independently_of_suffix:requires/2»,
    Term.true, Lynx.Except.andAlso_eq_true] at domain
  obtain ⟨⟨⟨integral, low⟩, high⟩, binary⟩ := domain
  obtain ⟨a, rfl⟩ := octet lower integral low high
  obtain ⟨tail, rfl⟩ := termBytes suffix binary
  have lowerSegment : integerSegment (.integer a.toNat) (.integer 8) 1 false =
      .ok (wireBytes [a]) := integerSegment_byte a
  have widthSegment : integerSegment (.integer 1) (.integer 16) 1 true = .ok (wireBytes [1, 0]) := rfl
  have templateSegment : integerSegment (.integer 506) (.integer 16) 1 true = .ok (wireBytes [250, 1]) := rfl
  have schemaSegment : integerSegment (.integer 113) (.integer 16) 1 true = .ok (wireBytes [113, 0]) := rfl
  have segment : binarySegment (wireBytes tail) (.atom "all") 8 = .ok (wireBytes tail) :=
    binarySegment_aligned _
  have join (first rest : List UInt8) :
      append (wireBytes first) (wireBytes rest) = .ok (wireBytes (first ++ rest)) :=
    append_bytes first rest
  have eval : «validate_binary/2» (wireBytes (oldHeader ++ (a :: tail))) .nil =
      .ok (.atom "ok") := by
    have headerOption : Elixir.Keyword.«get/3» .nil (.atom "header") (.atom "true") =
        .ok (.atom "true") := rfl
    have prepared := prepOld a tail
    have collected := acceptsPadded a
    unfold «validate_binary/2»
    simp only [wireBytes] at prepared collected ⊢
    simp [headerOption, prepared, collected, «__validation_error_result__/1»]
  unfold «binary_validation_pads_missing_writer_fields_independently_of_suffix:ensures/2»
  simp only [lowerSegment, widthSegment, templateSegment, schemaSegment, segment, join, Except.bind]
  change (do
    let validated ← «validate_binary/2» (wireBytes (oldHeader ++ (a :: tail))) .nil
    Erlang.erlang.«=:=/2» validated (.atom "ok")) = _
  rw [eval, Lynx.Except.ok_bind]
  rfl

end GridCodecProofs.OrderedOctetValidation
