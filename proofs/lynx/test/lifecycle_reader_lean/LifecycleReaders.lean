module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.LifecycleInvocationTest
public import Elixir.GridCodec.Lynx.HookedOctet

@[expose] public section
set_option maxRecDepth 8192
set_option maxHeartbeats 1000000

namespace GridCodecProofs.LifecycleReaders

open Lynx Lynx.Term.Bitstring
open Elixir.GridCodec.Lynx.HookedOctet
open Elixir.GridCodec.Lynx.LifecycleInvocationTest

private def header : List UInt8 := [1, 0, 157, 1, 35, 3, 7, 0]

private theorem headerSegment :
    integerSegment (.integer 72230222245857024) (.integer 64) 1 false = .ok (wireBytes header) := by cbv

private theorem byteSegment (byte : UInt8) :
    integerSegment (.integer (byte.toNat : Int)) (.integer 8) 1 false = .ok (wireBytes [byte]) :=
  integerSegment_byte byte

private theorem dataOctet (value : Term) (suffix : List UInt8)
    (checked : «after_decode_receives_headers_and_preserves_outcomes_for_every_octet:requires/3»
      value (.atom "nil") (wireBytes suffix) = .ok Term.true) :
    ∃ byte : UInt8, value = .integer byte.toNat := by
  cases value <;>
    simp [«after_decode_receives_headers_and_preserves_outcomes_for_every_octet:requires/3»,
      Erlang.erlang.«is_integer/1», Erlang.erlang.«is_binary/1», wireBytes, Term.true, Term.false] at checked
  rename_i value
  obtain ⟨number, rfl⟩ := Int.eq_ofNat_of_zero_le checked.1
  refine ⟨UInt8.ofNat number, ?_⟩
  simp [Nat.mod_eq_of_lt (show number < 256 by omega)]

private theorem dataSuffix (value origin suffix : Term)
    (checked : «after_decode_receives_headers_and_preserves_outcomes_for_every_octet:requires/3»
      value origin suffix = .ok Term.true) :
    ∃ bytes : List UInt8, suffix = wireBytes bytes := by
  cases suffix <;>
    simp [«after_decode_receives_headers_and_preserves_outcomes_for_every_octet:requires/3»,
      Erlang.erlang.«is_binary/1», Lynx.Except.andAlso, Term.true, Term.false] at checked
  rename_i data unused proof
  by_cases aligned : unused = 0
  · subst unused
    exact ⟨data.data.toList, by cases data; simp [wireBytes]⟩
  · simp [aligned] at checked

private theorem framedHeader (bytes : List UInt8) :
    ∃ entries, Elixir.GridCodec.Header.«decode_for/4» (wireBytes (header ++ bytes))
      (.integer 413) (.integer 803) (.integer 7) =
      .ok (.tuple #[.atom "ok", .map entries, wireBytes bytes]) ∧
      ∀ q, Term.mapLookup entries q = Term.mapLookup (headerBindings 1 413 803 7) q := by
  obtain ⟨entries, parsed, fields⟩ : ∃ entries,
      Elixir.GridCodec.Header.«decode/1» (wireBytes (header ++ bytes)) =
        .ok (.tuple #[.atom "ok", .map entries, wireBytes bytes]) ∧
      ∀ q, Term.mapLookup entries q = Term.mapLookup (headerBindings 1 413 803 7) q :=
    ⟨_, by
      simp [Elixir.GridCodec.Header.«decode/1», header, matchInteger_wireLE16,
        matchTail_wireBytes, extract_some]
      rfl, by simp only [headerBindings]; map_lookups⟩
  have keys := keysOf _ _ fields
  exact ⟨entries, by
    simp [Elixir.GridCodec.Header.«decode_for/4», parsed, ↓keys, headerBindings, Term.getMapKeys],
    fields⟩

theorem checkAll (value origin suffix : Term)
    (valid : «after_decode_receives_headers_and_preserves_outcomes_for_every_octet:requires/3»
       value origin suffix = .ok Term.true) :
    «after_decode_receives_headers_and_preserves_outcomes_for_every_octet:ensures/3»
      value origin suffix = .ok Term.true := by
  obtain ⟨bytes, rfl⟩ := dataSuffix value origin suffix valid
  obtain ⟨byte, rfl⟩ := dataOctet value bytes valid
  have readByte : matchInteger (wireBytes (byte :: bytes)) (.integer 8) 1 false false =
      some (.integer byte.toNat, wireBytes bytes) := matchInteger_byte byte bytes _
  have whole (data : List UInt8) : binarySegment (wireBytes data) (.atom "all") 8 =
      .ok (wireBytes data) := binarySegment_aligned _
  have payload : append (wireBytes [byte]) (wireBytes bytes) = .ok (wireBytes (byte :: bytes)) :=
    append_bytes _ _
  have joined : append (wireBytes header) (wireBytes (byte :: bytes)) =
      .ok (wireBytes (header ++ (byte :: bytes))) := append_bytes _ _
  simp [«after_decode_receives_headers_and_preserves_outcomes_for_every_octet:ensures/3», «decodings/3»,
    headerSegment, byteSegment, whole, payload, joined, Except.bind]
  obtain ⟨entries, parsed, fields⟩ := framedHeader (byte :: bytes)
  have keys := keysOf _ _ fields
  have tailOK := matchTail_wireBytes bytes
  have validByte : (byte.toNat : Int) ≤ 255 := by have := UInt8.toNat_lt byte; omega
  simp only [wireBytes] at parsed readByte tailOK
  by_cases refused : (byte.toNat : Int) = 42 <;>
    by_cases invalid : (byte.toNat : Int) = 43 <;>
    by_cases null : (byte.toNat : Int) = 255 <;> try omega
  all_goals
    simp [«decode/1», «decode/2», «decode_payload_with_optional_header/2»,
      «decode_versioned_payload/2», «decode_payload/1», «__gridcodec_after_decode_result__/2»,
      «__gridcodec_required_field__/2», Erlang.erlang.«is_map_key/2»,
      «after_decode/2», «__maybe_validate_decoded_result__/3», «validate_struct/1»,
      «__validate__/1», «__collect_type_validation_errors__/1», «__collect_validator_errors__/1»,
      «__validation_error_result__/1», «reader_reference/2», «decoded_reference/2»,
      «observed/1», «observed_header/1», Elixir.GridCodec.Struct.Lifecycle.«normalize_after_decode/2»,
      Elixir.GridCodec.Struct.Lifecycle.«normalize_hook_result/3»,
      wireBytes, parsed, ↓keys, headerBindings, readByte, tailOK, extract_some,
      Term.getMapKeys, Term.list, Elixir.Keyword.«get/2», Elixir.Keyword.«get/3», Erlang.lists.«keyfind/3»,
      Erlang.maps.«update/3», Term.mapPut, Erlang.erlang.«is_integer/1», Erlang.erlang.«is_atom/1»,
      Erlang.erlang.«is_list/1», Erlang.erlang.«is_map/1», Lynx.Except.andAlso, Lynx.Except.tryWith,
      Lynx.Exception.classTerm, Lynx.Exception.reason,
      Erlang.erlang.«==/2», Erlang.erlang.«>=/2», Int.isGE_compare,
      validByte, refused, invalid, null, Term.true, Term.false]

end GridCodecProofs.LifecycleReaders
