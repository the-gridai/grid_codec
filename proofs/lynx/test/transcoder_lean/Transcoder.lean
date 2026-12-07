module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.TranscoderTest

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.Transcoder

open Lynx Lynx.Term.Bitstring GridCodecProofs
open Elixir.GridCodec.Lynx.TranscoderTest
open Elixir.GridCodec.Lynx.OctetTranscoder

/-- The validate option chooses the mode; `true` means `:both`. -/
theorem mode (given chosen : String)
    (pair : (given, chosen) = ("false", "false") ∨ (given, chosen) = ("source", "source") ∨
      (given, chosen) = ("target", "target") ∨ (given, chosen) = ("both", "both") ∨
      (given, chosen) = ("true", "both"))
    (next : Term → Except Exception Term) :
    (do
      let value ← Elixir.Keyword.«get/3» (.list [.tuple #[.atom "validate", .atom given]])
        (.atom "validate") (.atom "source")
      let chosen ← Elixir.GridCodec.Transcoder.«normalize_validate_mode!/1» value
      next chosen) = next (.atom chosen) := by
  rcases pair with pair | pair | pair | pair | pair <;> cases pair <;> rfl

/-- The generated code and the reference read octets 8 and 9 of a framed binary. -/
theorem reads (h0 h1 h2 h3 h4 h5 h6 h7 a b : UInt8) (rest : List UInt8) :
    let bytes := h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: a :: b :: rest
    matchBinary (.bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _)) (.integer 8) 8 =
        some (.bitstring ⟨#[h0, h1, h2, h3, h4, h5, h6, h7]⟩ 0 (valid_aligned _),
          .bitstring ⟨(a :: b :: rest).toArray⟩ 0 (valid_aligned _)) ∧
      matchBinary (.bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _)) (.integer 9) 8 =
        some (.bitstring ⟨#[h0, h1, h2, h3, h4, h5, h6, h7, a]⟩ 0 (valid_aligned _),
          .bitstring ⟨(b :: rest).toArray⟩ 0 (valid_aligned _)) := by
  intro bytes
  have lower : matchBinary (wireBytes bytes) (.integer 8) 8 =
      some (wireBytes (bytes.take 8), wireBytes (bytes.drop 8)) :=
    matchBinary_wireBytes bytes 8 (by simp [bytes])
  have upper : matchBinary (wireBytes bytes) (.integer 9) 8 =
      some (wireBytes (bytes.take 9), wireBytes (bytes.drop 9)) :=
    matchBinary_wireBytes bytes 9 (by simp [bytes])
  simp only [bytes, List.take, List.drop, wireBytes] at lower upper
  exact ⟨lower, upper⟩

theorem unvalidated (h0 h1 h2 h3 h4 h5 h6 h7 a b : UInt8) (rest : List UInt8) :
    «unvalidated/1» (wireBytes (h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: a :: b :: rest)) =
      .ok Term.true := by
  obtain ⟨lower, upper⟩ := reads h0 h1 h2 h3 h4 h5 h6 h7 a b rest
  have readA := matchInteger_byte a (b :: rest) (valid_aligned _)
  have readB := matchInteger_byte b rest (valid_aligned _)
  have tailA := matchTail_wireBytes (b :: rest)
  have tailB := matchTail_wireBytes rest
  simp only [wireBytes] at tailA tailB
  simp only [wireBytes, «unvalidated/1», «fields/1», «transcode/2», «__transcode__/2», lower,
    upper, readA, readB, tailA, tailB, extract_some]
  simp only [Erlang.erlang.«is_binary/1», Erlang.erlang.«is_list/1», Lynx.Except.andAlso,
    mode "false" "false" (.inl rfl), mode "target" "target" (.inr (.inr (.inl rfl)))]
  by_cases left : (a.toNat : Int) = 255 <;> by_cases right : (b.toNat : Int) = 255 <;>
    simp [left, right, «octet/1», Elixir.GridCodec.Lynx.TranscodeTarget.«boxed/1»,
      Elixir.GridCodec.Lynx.TranscodeTarget.«encode/1»,
      Elixir.GridCodec.Lynx.TranscodeTarget.«new_binary/1», Erlang.erlang.«=:=/2_self»]

theorem gatedModes (h0 h1 h2 h3 h4 h5 h6 h7 a b : UInt8) (rest : List UInt8) (result : Term)
    (checked : Elixir.GridCodec.Lynx.OrderedOctets.«validate_binary/1»
      (wireBytes (h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: a :: b :: rest)) = .ok result) :
    «gated_modes/1» (wireBytes (h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: a :: b :: rest)) =
      .ok Term.true := by
  obtain ⟨lower, upper⟩ := reads h0 h1 h2 h3 h4 h5 h6 h7 a b rest
  have readA := matchInteger_byte a (b :: rest) (valid_aligned _)
  have readB := matchInteger_byte b rest (valid_aligned _)
  have tailA := matchTail_wireBytes (b :: rest)
  have tailB := matchTail_wireBytes rest
  simp only [wireBytes] at tailA tailB checked
  simp only [wireBytes, «gated_modes/1», «fields/1», «gated/2», «transcode/1», «transcode/2»,
    «__transcode__/2», lower, upper, readA, readB, tailA, tailB, extract_some, checked]
  simp only [Erlang.erlang.«is_binary/1», Erlang.erlang.«is_list/1», Lynx.Except.andAlso,
    mode "source" "source" (.inr (.inl rfl)), mode "both" "both" (.inr (.inr (.inr (.inl rfl)))),
    mode "true" "both" (.inr (.inr (.inr (.inr rfl))))]
  by_cases left : (a.toNat : Int) = 255 <;> by_cases right : (b.toNat : Int) = 255 <;>
    by_cases ok : result = .atom "ok" <;>
    simp [left, right, ok, «octet/1», Elixir.GridCodec.Lynx.TranscodeTarget.«boxed/1»,
      Elixir.GridCodec.Lynx.TranscodeTarget.«encode/1»,
      Elixir.GridCodec.Lynx.TranscodeTarget.«new_binary/1», Erlang.erlang.«=:=/2_self»]

def currentHeader : List UInt8 := [2, 0, 250, 1, 113, 0, 1, 0]

theorem currentGate (payload : List UInt8) :
    ∃ entries, Elixir.GridCodec.Header.«decode_for/4» (wireBytes (currentHeader ++ payload))
      (.integer 506) (.integer 113) (.integer 1) =
      .ok (.tuple #[.atom "ok", .map entries, wireBytes payload]) ∧
      ∀ q, Term.mapLookup entries q = Term.mapLookup (headerBindings 2 506 113 1) q := by
  obtain ⟨entries, decoded, fields⟩ : ∃ entries,
      Elixir.GridCodec.Header.«decode/1» (wireBytes (currentHeader ++ payload)) =
        .ok (.tuple #[.atom "ok", .map entries, wireBytes payload]) ∧
      ∀ q, Term.mapLookup entries q = Term.mapLookup (headerBindings 2 506 113 1) q :=
    ⟨_, by
      simp [currentHeader, Elixir.GridCodec.Header.«decode/1», matchInteger_wireLE16,
        matchTail_wireBytes, extract_some]
      rfl, by simp only [headerBindings]; map_lookups⟩
  have keys := keysOf _ _ fields
  exact ⟨entries, by
    simp [Elixir.GridCodec.Header.«decode_for/4», decoded, ↓keys, headerBindings, Term.getMapKeys],
    fields⟩

/-- Source validation returns a result for every current-header binary. -/
theorem validated (a b : UInt8) (tail : List UInt8) :
    ∃ result, Elixir.GridCodec.Lynx.OrderedOctets.«validate_binary/1»
      (wireBytes (currentHeader ++ a :: b :: tail)) = .ok result := by
  open Elixir.GridCodec.Lynx.OrderedOctets in
  have full : ¬ ((tail.length : Int) + 1 + 1) < 2 := by omega
  have prepared : «__prepare_validation_binary__/2» (wireBytes (currentHeader ++ a :: b :: tail))
      (.atom "true") = .ok (.tuple #[.atom "ok", wireBytes (a :: b :: tail)]) := by
    obtain ⟨entries, gate, fields⟩ := currentGate (a :: b :: tail)
    have keys := keysOf _ _ fields
    simp [«__prepare_validation_binary__/2», «__prepare_validation_payload__/2», gate, ↓keys,
      headerBindings, byteSize_wireBytes, full, Term.false, Term.getMapKeys]
  have skipZero : matchBinary (wireBytes (a :: b :: tail)) (.integer 0) 8 =
      some (wireBytes [], wireBytes (a :: b :: tail)) := matchBinary_byte_prefix [] _
  have skipOne : matchBinary (wireBytes (a :: b :: tail)) (.integer 1) 8 =
      some (wireBytes [a], wireBytes (b :: tail)) := matchBinary_byte_prefix [a] _
  have readLower : matchInteger (wireBytes (a :: b :: tail)) (.integer 8) 1 false false =
      some (.integer a.toNat, wireBytes (b :: tail)) := matchInteger_byte a (b :: tail) _
  have readUpper : matchInteger (wireBytes (b :: tail)) (.integer 8) 1 false false =
      some (.integer b.toNat, wireBytes tail) := matchInteger_byte b tail _
  have collected : ∃ errors, «__collect_binary_validation_errors__/1» (wireBytes (a :: b :: tail)) =
      .ok errors := by
    by_cases aNull : (a.toNat : Int) = 255 <;> by_cases bNull : (b.toNat : Int) = 255 <;>
      by_cases ordered : (a.toNat : Int) ≤ (b.toNat : Int) <;>
      simp [«__collect_binary_validation_errors__/1», skipZero, skipOne, readLower, readUpper,
        matchTail_wireBytes, extract_some, aNull, bNull, ordered, Erlang.erlang.«==/2»,
        Term.equal_eq_decide, Term.true, Term.false,
        Elixir.GridCodec.ValidationError.«invariant_failed/4»]
  obtain ⟨errors, collectedEq⟩ := collected
  have reported : ∃ result, «__validation_error_result__/1» errors = .ok result := by
    unfold «__validation_error_result__/1»
    split <;> exact ⟨_, rfl⟩
  obtain ⟨result, reportedEq⟩ := reported
  have headerOption : Elixir.Keyword.«get/3» .nil (.atom "header") (.atom "true") =
      .ok (.atom "true") := rfl
  simp only [wireBytes] at prepared collectedEq
  unfold «validate_binary/1» «validate_binary/2»
  simp only [wireBytes]
  simp [headerOption, prepared, collectedEq, reportedEq]
  split <;> simp

theorem gatedLaw (payload : Term)
    (requires : «source_validation_gates_codec_binaries:requires/1» payload = .ok Term.true) :
    «source_validation_gates_codec_binaries:ensures/1» payload = .ok Term.true := by
  cases payload <;>
    simp [«source_validation_gates_codec_binaries:requires/1», Erlang.erlang.«is_binary/1»]
      at requires
  rename_i storage last valid
  by_cases aligned : last = 0
  case neg => simp [aligned] at requires
  subst last
  rcases storage with ⟨⟨bytes⟩⟩
  simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size] at requires
  have long : 2 ≤ bytes.length := by
    have short : ¬ (bytes.length : Int) < 2 := fun less => requires (Int.compare_eq_lt.mpr less)
    omega
  match bytes, long with
  | a :: b :: tail, _ =>
    have headerSegment : integerSegment (.integer 144390072173592832) (.integer 64) 1 false =
        .ok (wireBytes currentHeader) := by rfl
    have payloadSegment : binarySegment (.bitstring ⟨⟨a :: b :: tail⟩⟩ 0 valid) (.atom "all") 8 =
        .ok (wireBytes (a :: b :: tail)) := binarySegment_aligned _
    have join : append (wireBytes currentHeader) (wireBytes (a :: b :: tail)) =
        .ok (wireBytes (currentHeader ++ a :: b :: tail)) := append_bytes _ _
    obtain ⟨result, checked⟩ := validated a b tail
    have holds := gatedModes 2 0 250 1 113 0 1 0 a b tail result checked
    simp only [currentHeader, wireBytes, List.cons_append, List.nil_append] at headerSegment payloadSegment join holds
    simp only [«source_validation_gates_codec_binaries:ensures/1», headerSegment, payloadSegment,
      join, Except.bind]
    exact holds

end GridCodecProofs.Transcoder
