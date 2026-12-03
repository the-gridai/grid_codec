module

public import Elixir.GridCodec.Lynx.RefinementTest

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.Refinement

open Lynx
open Elixir.GridCodec.Lynx

theorem public_writers (value : Term)
    (input : RefinementTest.«validated_and_unchecked_refined_octet_writers_respect_the_boundary:requires/1» value =
      .ok Term.true) :
    RefinementTest.«validated_and_unchecked_refined_octet_writers_respect_the_boundary:ensures/1» value =
      .ok Term.true := by
  cases value <;> simp [RefinementTest.«validated_and_unchecked_refined_octet_writers_respect_the_boundary:requires/1»,
    Erlang.erlang.«is_integer/1», Term.true, Term.false] at input
  rename_i value
  obtain ⟨lower, upper⟩ := input
  let opts := Term.list [Term.tuple #[.atom "header", .atom "false"]]
  have option : Elixir.Keyword.«get/3» opts (.atom "header") (.atom "true") = .ok (.atom "false") := rfl
  dsimp only [opts] at option
  have unframed : Term.isMember (.atom "false") [.atom "false", .atom "nil"] = .atom "true" := rfl
  have segment : Term.Bitstring.integerSegment (.integer value) (.integer 8) 1 false =
      .ok (Term.Bitstring.ofBits (Term.Bitstring.integerBits value 8 false)) :=
    Term.Bitstring.integerSegment_bits value 8
  by_cases accepted : value < 128
  all_goals
    simp [RefinementTest.«validated_and_unchecked_refined_octet_writers_respect_the_boundary:ensures/1»,
      RefinementTest.«checked_reference/1», RefinementTest.«public_rejection/0»,
      CheckedRefinedOctet.«encode/2», UncheckedRefinedOctet.«encode/2»,
      CheckedRefinedOctet.«__validate__/1», CheckedRefinedOctet.«__collect_type_validation_errors__/1»,
      CheckedRefinedOctet.«__collect_validator_errors__/1», CheckedRefinedOctet.«__validation_error_result__/1»,
      CheckedRefinedOctet.«encode_payload/1», UncheckedRefinedOctet.«encode_payload/1», LowOctet.«refine/1»,
      Term.getMapKeys, option, unframed, segment, Lynx.Except.tryWith, Lynx.Exception.classTerm,
      Lynx.Exception.reason, Elixir.GridCodec.ValidationError.«invariant_failed/4»,
      Erlang.erlang.«map_get/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«is_integer/1», lower, upper, accepted, Term.true, Term.false]
  all_goals rfl

end GridCodecProofs.Refinement
