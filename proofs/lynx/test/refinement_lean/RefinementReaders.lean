module

public import Elixir.GridCodec.Lynx.RefinementTest

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.Refinement

open Lynx Term.Bitstring
open Elixir.GridCodec.Lynx

theorem public_readers (value suffix : Term)
    (input : RefinementTest.«refined_octet_reads_base_wire_and_checks_explicit_decoded_validation:requires/2»
      value suffix = .ok Term.true) :
    RefinementTest.«refined_octet_reads_base_wire_and_checks_explicit_decoded_validation:ensures/2»
      value suffix = .ok Term.true := by
  simp only [RefinementTest.«refined_octet_reads_base_wire_and_checks_explicit_decoded_validation:requires/2»,
    Term.true, Lynx.Except.andAlso_eq_true] at input
  obtain ⟨⟨⟨integral, low⟩, high⟩, binary⟩ := input
  cases value <;> simp [Erlang.erlang.«is_integer/1», Term.false] at integral
  rename_i value
  have lower : 0 ≤ value := by simpa [Term.false, Term.true] using low
  have upper : value ≤ 255 := by simpa [Term.false, Term.true] using high
  cases suffix <;> simp [Erlang.erlang.«is_binary/1», Term.false] at binary
  rename_i storage tail _
  have aligned : tail = 0 := by
    by_cases aligned : tail = 0
    · exact aligned
    · simp [aligned] at binary
  subst tail
  rcases storage with ⟨⟨suffix⟩⟩
  let byte := UInt8.ofNat value.toNat
  have octet : (byte.toNat : Int) = value := by
    have fits : value.toNat < 256 := by omega
    simpa [byte, UInt8.toNat_ofNat', Nat.mod_eq_of_lt fits] using Int.toNat_of_nonneg lower
  have segment : integerSegment (.integer value) (.integer 8) 1 false = .ok (wireBytes [byte]) := by
    rw [← octet]
    exact integerSegment_byte byte
  have suffixSegment : binarySegment (wireBytes suffix) (.atom "all") 8 = .ok (wireBytes suffix) :=
    binarySegment_aligned _
  have join : append (wireBytes [byte]) (wireBytes suffix) = .ok (wireBytes (byte :: suffix)) :=
    append_bytes [byte] suffix
  have zero : matchBinary (wireBytes (byte :: suffix)) (.integer 0) 8 =
      some (wireBytes [], wireBytes (byte :: suffix)) := matchBinary_byte_prefix [] _
  have readByte : matchInteger (wireBytes (byte :: suffix)) (.integer 8) 1 false false =
      some (.integer value, wireBytes suffix) := by
    rw [← octet]
    exact matchInteger_byte byte suffix _
  have wholeTail := matchTail_wireBytes suffix
  let plain := Term.list [.tuple #[.atom "header", .atom "false"]]
  let checked := Term.list [.tuple #[.atom "header", .atom "false"], .tuple #[.atom "validate", .atom "decoded"]]
  have headerPlain : Elixir.Keyword.«get/3» plain (.atom "header") (.atom "true") = .ok (.atom "false") := rfl
  have headerChecked : Elixir.Keyword.«get/3» checked (.atom "header") (.atom "true") = .ok (.atom "false") := rfl
  have metadataPlain : Elixir.Keyword.«get/2» plain (.atom "__gridcodec_header__") = .ok (.atom "nil") := rfl
  have metadataChecked : Elixir.Keyword.«get/2» checked (.atom "__gridcodec_header__") = .ok (.atom "nil") := rfl
  have validatePlain : Elixir.Keyword.«get/3» plain (.atom "validate") (.atom "none") = .ok (.atom "none") := rfl
  have validateChecked : Elixir.Keyword.«get/3» checked (.atom "validate") (.atom "none") = .ok (.atom "decoded") := rfl
  dsimp only [plain, checked] at headerPlain headerChecked metadataPlain metadataChecked validatePlain validateChecked
  have unframed : Term.isMember (.atom "false") [.atom "false", .atom "nil"] = .atom "true" := rfl
  have unchecked : Term.isMember (.atom "none") [.atom "false", .atom "none"] = .atom "true" := rfl
  have explicitlyChecked : Term.isMember (.atom "decoded") [.atom "true", .atom "decoded"] = .atom "true" := rfl
  have bypass : Term.isMember (.atom "decoded") [.atom "false", .atom "none"] = .atom "false" := rfl
  change RefinementTest.«refined_octet_reads_base_wire_and_checks_explicit_decoded_validation:ensures/2»
    (.integer value) (wireBytes suffix) = _
  simp only [RefinementTest.«refined_octet_reads_base_wire_and_checks_explicit_decoded_validation:ensures/2»,
    segment, suffixSegment, join, Except.bind, Lynx.Except.ok_bind, zero, readByte, wholeTail, extract_some]
  simp only [wireBytes] at readByte wholeTail
  simp [CheckedRefinedOctet.«decode/2», CheckedRefinedOctet.«decode_payload_with_optional_header/2»,
    CheckedRefinedOctet.«decode_payload/1», headerPlain, headerChecked, metadataPlain, metadataChecked,
    unframed, wireBytes, readByte, wholeTail, extract_some]
  by_cases sentinel : value = 255 <;> by_cases accepted : value < 128
  all_goals
    simp [RefinementTest.«decoded_value/1», RefinementTest.«decoded_checked_reference/1»,
      RefinementTest.«public_rejection/0», CheckedRefinedOctet.«__maybe_validate_decoded_result__/3»,
      CheckedRefinedOctet.«validate_struct/1», CheckedRefinedOctet.«__validate__/1»,
      CheckedRefinedOctet.«__collect_type_validation_errors__/1», CheckedRefinedOctet.«__collect_validator_errors__/1»,
      CheckedRefinedOctet.«__validation_error_result__/1», validatePlain, validateChecked, unchecked,
      explicitlyChecked, bypass, Lynx.Except.tryWith, Term.getMapKeys, Erlang.erlang.«is_integer/1»,
      Elixir.GridCodec.ValidationError.«invariant_failed/4», Erlang.erlang.«map_get/2»,
      Erlang.erlang.«is_map_key/2», Lynx.Exception.classTerm, Lynx.Exception.reason,
      LowOctet.«refine/1», lower, upper, sentinel, accepted, Term.true, Term.false]
  all_goals rfl

end GridCodecProofs.Refinement
