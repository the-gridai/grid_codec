module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.LifecycleInvocationTest
public import Elixir.GridCodec.Lynx.HookedOctet

@[expose] public section
set_option maxRecDepth 8192
set_option maxHeartbeats 1000000

namespace GridCodecProofs.LifecycleWriters

open Lynx Lynx.Term.Bitstring
open Elixir.GridCodec.Lynx.HookedOctet
open Elixir.GridCodec.Lynx.LifecycleInvocationTest

local macro "evalHookWriters" : tactic => `(tactic|
  (simp [«encodings/1», «encode/1», «encode/2», «new_binary/1»,
   «__gridcodec_before_encode__/2», «before_encode/2», «__validate__/1», «encode_payload/1»,
   «__collect_type_validation_errors__/1», «__collect_validator_errors__/1»,
   «__validation_error_result__/1», «encode_map/1»,
   Elixir.GridCodec.Struct.Lifecycle.«normalize_before_encode/2»,
   Elixir.GridCodec.Struct.Lifecycle.«normalize_hook_result/3»,
   Term.getMapKeys, Term.list, Erlang.erlang.«is_integer/1», Erlang.erlang.«is_atom/1»,
   Erlang.erlang.«is_list/1», Erlang.erlang.«is_map/1», Erlang.lists.«keyfind/3»,
   Erlang.maps.«update/3», Term.mapPut, Lynx.Except.andAlso,
   Elixir.Keyword.«get/3», Elixir.Map.«from_struct/1», Erlang.maps.«remove/2»,
   Lynx.Except.tryWith, Term.true, Term.false, *]))

theorem refuses (reason : Term) (dispatcher : Dispatcher) :
    «before_encode_preserves_every_rejection_reason:ensures/1» dispatcher reason = .ok Term.true := by
  unfold «before_encode_preserves_every_rejection_reason:ensures/1» «refusals/1»
  evalHookWriters

theorem invalid (reason : Term) (dispatcher : Dispatcher) :
    «before_encode_rejects_invalid_returns_with_the_original_reason:ensures/1» dispatcher reason = .ok Term.true := by
  unfold «before_encode_rejects_invalid_returns_with_the_original_reason:ensures/1» «invalid_returns/1»
  evalHookWriters

private theorem integerIsNotNil (value : Int) :
    Erlang.erlang.«==/2» (.integer value) (.atom "nil") = .ok Term.false := by
  simp [Erlang.erlang.«==/2», Term.false]

private theorem octetFitsBinary (value : Int) :
    binarySegment (ofBits (integerBits value 8 false)) (.atom "all") 8 =
      .ok (ofBits (integerBits value 8 false)) := by
  have length := pack_bitSize (integerBits value 8 false)
  rw [integerBits_length] at length
  change bitSize _ 0 = 8 at length
  simp [binarySegment, ofBits, integerBits_length, length]

theorem writes (value : Term)
    (valid : «before_encode_repairs_every_required_octet:requires/1» value = .ok Term.true)
    (dispatcher : Dispatcher) :
    «before_encode_repairs_every_required_octet:ensures/1» dispatcher value = .ok Term.true := by
  cases value <;>
    simp [«before_encode_repairs_every_required_octet:requires/1», Erlang.erlang.«is_integer/1»] at valid
  rename_i number
  have domain : 0 ≤ number ∧ number < 254 := by simpa [Term.true, Term.false] using valid
  have lowBound : number ≤ 255 := by omega
  have highBound : number + 1 ≤ 255 := by omega
  have highPositive : 0 ≤ number + 1 := by omega
  unfold «before_encode_repairs_every_required_octet:ensures/1» «writer_reference/1»
  evalHookWriters
  simp [integerIsNotNil, integerSegment, octetFitsBinary, Except.bind, append_bits]

end GridCodecProofs.LifecycleWriters
