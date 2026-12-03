module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.PresenceTest

@[expose] public section
set_option maxRecDepth 8192

namespace GridCodecProofs.Presence

open Lynx Lynx.Term.Bitstring GridCodecProofs
open Elixir.GridCodec.Lynx.PresenceTest

def headerless : Term := .cons (.tuple #[.atom "header", .atom "false"]) .nil

theorem decodeWithoutHeader (input : List UInt8) :
    Elixir.GridCodec.Lynx.PresenceOctets.«decode/2» (wireBytes input) headerless =
      Elixir.GridCodec.Lynx.PresenceOctets.«decode_payload/1» (wireBytes input) := by
  have headerOption : Elixir.Keyword.«get/3» headerless (.atom "header") (.atom "true") =
      .ok (.atom "false") := rfl
  have headerInfo : Elixir.Keyword.«get/2» headerless (.atom "__gridcodec_header__") =
      .ok (.atom "nil") := rfl
  have validateOption : Elixir.Keyword.«get/3» headerless (.atom "validate") (.atom "none") =
      .ok (.atom "none") := rfl
  unfold headerless at headerOption headerInfo validateOption ⊢
  unfold Elixir.GridCodec.Lynx.PresenceOctets.«decode/2»
  simp only [wireBytes, headerOption, Bind.bind, Except.bind, Pure.pure, Except.pure,
    Lynx.Except.guard, Lynx.Except.tryWith_ok, Lynx.Term.getMapKeys,
    show Lynx.Term.isMember (.atom "false") [.atom "false", .atom "nil"] = .atom "true" from rfl,
    Elixir.GridCodec.Lynx.PresenceOctets.«decode_payload_with_optional_header/2», headerInfo,
    Elixir.GridCodec.Lynx.PresenceOctets.«__maybe_validate_decoded_result__/3», validateOption,
    show Lynx.Term.isMember (.atom "none") [.atom "false", .atom "none"] = .atom "true" from rfl]
  cases Elixir.GridCodec.Lynx.PresenceOctets.«decode_payload/1»
    (.bitstring ⟨input.toArray⟩ 0 (Lynx.Term.Bitstring.valid_aligned _)) <;> rfl

theorem decode (a b c d : UInt8) (rest : List UInt8) :
    «decode_applies_presence_rules:ensures/1» (wireBytes (a :: b :: c :: d :: rest)) =
      .ok Term.true := by
  have readA := matchInteger_byte a (b :: c :: d :: rest) (valid_aligned _)
  have readB := matchInteger_byte b (c :: d :: rest) (valid_aligned _)
  have readC := matchInteger_byte c (d :: rest) (valid_aligned _)
  have readD := matchInteger_byte d rest (valid_aligned _)
  have tail := matchTail_wireBytes rest
  have payload := decodeWithoutHeader (a :: b :: c :: d :: rest)
  unfold headerless at payload
  dsimp only [wireBytes] at payload tail ⊢
  simp only [«decode_applies_presence_rules:ensures/1», «decoded/1», payload,
    Elixir.GridCodec.Lynx.PresenceOctets.«decode_payload/1», readA, readB, readC, readD, tail,
    extract_some, Lynx.Term.list]
  by_cases nullA : (a.toNat : Int) = 255
  · simp [nullA, Elixir.GridCodec.Lynx.PresenceOctets.«__gridcodec_required_field__/2»,
      Erlang.erlang.«is_map_key/2», Lynx.Exception.classTerm, Lynx.Exception.reason,
      Erlang.erlang.«=:=/2_self»]
  · by_cases nullC : (c.toNat : Int) = 255 <;> by_cases nullD : (d.toNat : Int) = 255 <;>
      simp [nullA, nullC, nullD, Elixir.GridCodec.Lynx.PresenceOctets.«__gridcodec_required_field__/2»,
        Erlang.erlang.«is_map_key/2», «defaulted/1», «nullable/1», Erlang.erlang.«=:=/2_self»]

theorem geTrue {a b : Int} (h : b ≤ a) : (compare a b).isGE = true := by
  cases order : compare a b
  · have := Int.compare_eq_lt.mp order
    omega
  · rfl
  · rfl

theorem leTrue {a b : Int} (h : a ≤ b) : (compare a b).isLE = true := by
  cases order : compare a b
  · rfl
  · rfl
  · have := Int.compare_eq_gt.mp order
    omega

/-- An integer in `0..255` written as one octet. -/
theorem segment (x : Int) (low : 0 ≤ x) (high : x ≤ 255) :
    integerSegment (.integer x) (.integer 8) 1 false =
      .ok (.bitstring ⟨[UInt8.ofNat x.toNat].toArray⟩ 0 (valid_aligned _)) := by
  have value : ((UInt8.ofNat x.toNat).toNat : Int) = x := by
    have small : x.toNat < 256 := by omega
    simpa [UInt8.toNat_ofNat, Nat.mod_eq_of_lt small] using Int.toNat_of_nonneg low
  have byte := integerSegment_byte (UInt8.ofNat x.toNat)
  rw [value] at byte
  exact byte

theorem encode (dispatch : Dispatcher) (i c p : Int) (level cache : Term)
    (idLow : 0 ≤ i) (idHigh : i ≤ 254) (countLow : 0 ≤ c) (countHigh : c ≤ 255)
    (plainLow : 0 ≤ p) (plainHigh : p ≤ 255) :
    «encode_applies_presence_rules:ensures/5» dispatch (.integer i) (.integer c) (.integer p)
      level cache = .ok Term.true := by
  have headerOption : Elixir.Keyword.«get/3» (Term.list [.tuple #[.atom "header", .atom "false"]])
      (.atom "header") (.atom "true") = .ok (.atom "false") := rfl
  by_cases countNull : c = 255 <;> by_cases plainNull : p = 255 <;>
    simp [«encode_applies_presence_rules:ensures/5», «nullable/1», countNull, plainNull,
      Elixir.GridCodec.Lynx.PresenceOctets.«encode/2»,
      Elixir.GridCodec.Lynx.PresenceOctets.«encode_payload/1»,
      Elixir.GridCodec.Lynx.PresenceOctets.«encode_map/1», Elixir.Map.«from_struct/1»,
      Lynx.Term.getMapKeys, Erlang.maps.«remove/2», Erlang.erlang.«is_integer/1»,
      Erlang.erlang.«>=/2», Erlang.erlang.«=</2», Erlang.erlang.«==/2», Lynx.Except.andAlso,
      Erlang.erlang.«is_atom/1», headerOption, Lynx.Term.list,
      geTrue idLow, leTrue (by omega : i ≤ 255), geTrue countLow, leTrue countHigh,
      geTrue plainLow, leTrue plainHigh, geTrue (by decide : (0 : Int) ≤ 3),
      leTrue (by decide : (3 : Int) ≤ 255), segment i idLow (by omega), segment c countLow countHigh,
      segment p plainLow plainHigh, segment 3 (by decide) (by decide),
      segment 255 (by decide) (by decide), append_bytes, Except.bind,
      Erlang.erlang.«=:=/2_self»]

end GridCodecProofs.Presence
