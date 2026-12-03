module

public import Elixir.GridCodec.Struct.Lifecycle
public import Elixir.GridCodec.Lynx.LifecycleOutcomeTest

@[expose] public section

namespace GridCodecProofs.LifecycleOutcome

open Lynx
open Elixir.GridCodec.Lynx.LifecycleOutcomeTest
open Elixir.GridCodec.Struct.Lifecycle

private theorem taggedResults (name : String) (tag result : Term) :
    ∃ value, «normalize_hook_result/3» (.atom name) tag result = .ok value ∧
      «specified/3» (.atom name) result tag = .ok value := by
  cases result with
  | map entries =>
    cases lookup : Term.mapLookup entries (.atom "__struct__") with
    | none => simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys_single, lookup]
    | some value =>
      by_cases sameType : value = .atom name <;>
        simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys_single, lookup,
          Erlang.erlang.«==/2», Erlang.erlang.«=:=/2», sameType, Term.true, Term.false]
  | tuple fields =>
    obtain ⟨fields⟩ := fields
    rcases fields with _ | ⟨status, _ | ⟨value, _ | ⟨extra, rest⟩⟩⟩
    · simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys]
    · simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys]
    · cases status with
      | atom status =>
        by_cases raised : status = "error"
        · simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys, raised]
        by_cases accepted : status = "ok"
        · subst status
          cases value with
          | map entries =>
            have tupleKeys : Term.getMapKeys [.atom "__struct__"] (.tuple #[.atom "ok", .map entries]) =
                [] := rfl
            cases lookup : Term.mapLookup entries (.atom "__struct__") with
            | none => simp [«normalize_hook_result/3», «specified/3», tupleKeys, Term.getMapKeys_single, lookup]
            | some owner =>
              by_cases sameType : owner = .atom name <;>
                simp [«normalize_hook_result/3», «specified/3», tupleKeys, Term.getMapKeys_single, lookup,
                  Erlang.erlang.«==/2», Erlang.erlang.«=:=/2», sameType, Term.true, Term.false]
          | _ => simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys]
        · simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys, raised, accepted]
      | _ => simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys]
    · simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys]
  | _ => simp [«normalize_hook_result/3», «specified/3», Term.getMapKeys]

theorem normalize (codec result : Term)
    (valid : «lifecycle_normalizes_every_hook_result:requires/2» codec result = .ok Term.true) :
    «lifecycle_normalizes_every_hook_result:ensures/2» codec result = .ok Term.true := by
  cases codec <;>
    simp [«lifecycle_normalizes_every_hook_result:requires/2», Erlang.erlang.«is_atom/1»] at valid
  rename_i name
  obtain ⟨before, actualBefore, expectedBefore⟩ :=
    taggedResults name (.atom "invalid_before_encode_return") result
  obtain ⟨after, actualAfter, expectedAfter⟩ :=
    taggedResults name (.atom "invalid_after_decode_return") result
  simp [«lifecycle_normalizes_every_hook_result:ensures/2», «normalize_before_encode/2»,
    «normalize_after_decode/2», actualBefore, expectedBefore, actualAfter, expectedAfter]

end GridCodecProofs.LifecycleOutcome
