module

public import GridCodecProofs
public import Elixir.GridCodec.Lynx.IntegerWriterTest
public import Elixir.GridCodec.Lynx.Types.Side
public import Elixir.GridCodec.Lynx.Types.Side16
public import Elixir.GridCodec.Lynx.Types.Side32

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs

open Lynx Lynx.Term.Bitstring
open Elixir.GridCodec.Lynx.IntegerWriterTest

private theorem integerSegment_exactBits (value : Int) (size : Nat) (little : Bool) :
    integerSegment (.integer value) (.integer size) 1 little =
      .ok (ofBits (integerBits value size little)) := by
  simp [integerSegment]

private theorem binarySegment_wholeOctets (value : Int) (size : Nat) (little : Bool) :
    binarySegment (ofBits (integerBits value (size * 8) little)) (.atom "all") 8 =
      .ok (ofBits (integerBits value (size * 8) little)) := by
  have length := pack_bitSize (integerBits value (size * 8) little)
  rw [integerBits_length] at length
  have aligned : (⟨(size * 8) % 8, Nat.mod_lt _ (by decide)⟩ : Fin 8) = 0 := by
    apply Fin.ext
    simp
  rw [aligned] at length
  simp [binarySegment, ofBits, length]

private theorem octetSegment (value : Int) :
    integerSegment (.integer value) (.integer 8) 1 false =
      .ok (ofBits (integerBits value 8 false)) :=
  integerSegment_exactBits value 8 false

private theorem referenceLowFirst (value : Int) (size : Nat) :
    «low_first/2» (.integer value) (.integer size) =
      .ok (ofBits (integerBits value (size * 8) true)) := by
  induction size generalizing value with
  | zero =>
    change «low_first/2» (.integer value) (.integer 0) = .ok (ofBits [])
    rw [«low_first/2».eq_def]
    rfl
  | succ size ih =>
    rw [«low_first/2».eq_def]
    change (do
      let next ← Erlang.erlang.«bsr/2» (.integer value) (.integer 8)
      let remaining ← Erlang.erlang.«-/2» (.integer ((size + 1 : Nat) : Int)) (.integer 1)
      let rest ← «low_first/2» next remaining
      Except.bind (integerSegment (.integer value) (.integer 8) 1 false) fun octet =>
        Except.bind (binarySegment rest (.atom "all") 8) (append octet)) = _
    simp only [Erlang.erlang.«bsr/2», Erlang.erlang.«-/2», Int.natCast_succ, Int.add_sub_cancel,
      Lynx.Except.ok_bind, ih, octetSegment, binarySegment_wholeOctets,
      Except.bind, append_bits]
    have width : (size + 1) * 8 = 8 + size * 8 := by omega
    rw [width, integerBits_little_append value 8 (size * 8) (by decide), integerBits_single_octet]

private theorem referenceHighFirst (value : Int) (size : Nat) :
    «high_first/2» (.integer value) (.integer size) =
      .ok (ofBits (integerBits value (size * 8) false)) := by
  induction size generalizing value with
  | zero =>
    change «high_first/2» (.integer value) (.integer 0) = .ok (ofBits [])
    rw [«high_first/2».eq_def]
    rfl
  | succ size ih =>
    rw [«high_first/2».eq_def]
    change (do
      let next ← Erlang.erlang.«bsr/2» (.integer value) (.integer 8)
      let remaining ← Erlang.erlang.«-/2» (.integer ((size + 1 : Nat) : Int)) (.integer 1)
      let rest ← «high_first/2» next remaining
      Except.bind (binarySegment rest (.atom "all") 8) fun head =>
        Except.bind (integerSegment (.integer value) (.integer 8) 1 false) (append head)) = _
    simp only [Erlang.erlang.«bsr/2», Erlang.erlang.«-/2», Int.natCast_succ, Int.add_sub_cancel,
      Lynx.Except.ok_bind, ih, octetSegment, binarySegment_wholeOctets,
      Except.bind, append_bits, Nat.succ_mul, integerBits_add]

private theorem writerInput (data width : Term) (check : Except Exception Term)
    (passed : Lynx.Except.andAlso
      (Lynx.Except.andAlso (Erlang.erlang.«is_map/1» data) («supported_width?/1» width))
      check true = .ok Term.true) :
    (∃ entries, data = .map entries) ∧
      (width = .integer 1 ∨ width = .integer 2 ∨ width = .integer 4 ∨ width = .integer 8) := by
  simp only [Term.true, Lynx.Except.andAlso_eq_true] at passed
  obtain ⟨⟨isMap, supported⟩, _⟩ := passed
  constructor
  · cases data <;> simp [Erlang.erlang.«is_map/1», Term.true, Term.false] at isMap ⊢
  · unfold «supported_width?/1» at supported
    split at supported <;> simp_all

private theorem validSelected (selected : Term) (lower upper : Int)
    (passed : «valid_value?/3» selected (.integer lower) (.integer upper) = .ok Term.true) :
    selected = .atom "nil" ∨
      ∃ value, selected = .integer value ∧ lower ≤ value ∧ value ≤ upper := by
  cases selected <;> simp [«valid_value?/3», Erlang.erlang.«is_integer/1», Term.true, Term.false]
    at passed ⊢
  case atom name =>
    by_cases isNil : name = "nil"
    · exact isNil
    · split at passed
      · simp_all
      · simp at passed
  case integer value =>
    by_cases lowerOk : lower ≤ value <;> by_cases upperOk : value ≤ upper <;> simp_all

-- Once the width and selected value are known, the generated writer takes its
-- numeric or null branch. The two reference recurrences supply the same bits.
local macro "rewriteReference " width:num : tactic => `(tactic|
  (have low (value : Int) : «low_first/2» (.integer value) (.integer $width) =
        .ok (ofBits (integerBits value ($width * 8) true)) := referenceLowFirst value $width
   have high (value : Int) : «high_first/2» (.integer value) (.integer $width) =
        .ok (ofBits (integerBits value ($width * 8) false)) := referenceHighFirst value $width
   rw [low, high]
   simp only [Lynx.Except.ok_bind, Nat.reduceMul]))

local macro "proveIntegerWriter " requirement:ident inputCheck:ident expectation:ident
    implementation:ident : tactic => `(tactic|
  (intro data fallback width valid
   unfold $requirement $inputCheck at valid
   obtain ⟨⟨entries, dataEq⟩, widthCases⟩ := writerInput _ _ _ valid
   subst data
   rcases widthCases with widthEq | widthEq | widthEq | widthEq <;> subst width <;>
     cases lookup : Term.mapLookup entries (.atom "value") <;>
     simp [Term.getMapKeys_single, lookup, «supported_width?/1», «half/1»,
       Erlang.erlang.«is_map/1»] at valid <;>
     obtain selectedEq | ⟨value, selectedEq, lowerOk, upperOk⟩ := validSelected _ _ _ valid <;>
     unfold $expectation $implementation <;>
     simp [«reference/4», «half/1»,
       Term.getMapKeys_single, Erlang.erlang.«is_integer/1», integerSegment, *]
   all_goals
     first
     | rewriteReference 1
     | rewriteReference 2
     | rewriteReference 4
     | rewriteReference 8
   all_goals try rw [integerBits_single_octet]
   all_goals exact Erlang.erlang.«=:=/2_self» _))

theorem unsignedWriters : ∀ data fallback width,
    «unsigned_integer_writers_emit_positional_octets:requires/3» data fallback width = .ok Term.true →
    «unsigned_integer_writers_emit_positional_octets:ensures/3» data fallback width = .ok Term.true := by
  proveIntegerWriter «unsigned_integer_writers_emit_positional_octets:requires/3»
    «valid_unsigned_input?/3» «unsigned_integer_writers_emit_positional_octets:ensures/3» «unsigned/3»

theorem signedWriters : ∀ data fallback width,
    «signed_integer_writers_emit_positional_octets:requires/3» data fallback width = .ok Term.true →
    «signed_integer_writers_emit_positional_octets:ensures/3» data fallback width = .ok Term.true := by
  proveIntegerWriter «signed_integer_writers_emit_positional_octets:requires/3»
    «valid_signed_input?/3» «signed_integer_writers_emit_positional_octets:ensures/3» «signed/3»

private theorem enumWriterInput (data width : Term) (check : Except Exception Term)
    (passed : Lynx.Except.andAlso
      (Lynx.Except.andAlso (Erlang.erlang.«is_map/1» data) («enum_width?/1» width))
      check true = .ok Term.true) :
    (∃ entries, data = .map entries) ∧
      (width = .integer 1 ∨ width = .integer 2 ∨ width = .integer 4) := by
  simp only [Term.true, Lynx.Except.andAlso_eq_true] at passed
  obtain ⟨⟨isMap, supported⟩, _⟩ := passed
  constructor
  · cases data <;> simp [Erlang.erlang.«is_map/1», Term.true, Term.false] at isMap ⊢
  · unfold «enum_width?/1» at supported
    split at supported <;> simp_all

private theorem enumSelected (selected : Term) (passed : «enum_value?/1» selected = .ok Term.true) :
    selected = .atom "nil" ∨ selected = .atom "bid" ∨ selected = .atom "ask" ∨
      ∃ value : Int, selected = .integer value := by
  unfold «enum_value?/1» at passed
  split at passed <;> try simp_all
  cases selected <;> simp [Erlang.erlang.«is_integer/1», Term.true, Term.false] at passed ⊢

theorem enumWriters (data fallback width : Term)
    (valid : «enum_writers_emit_positional_octets:requires/3» data fallback width = .ok Term.true) :
    «enum_writers_emit_positional_octets:ensures/3» data fallback width = .ok Term.true := by
  unfold «enum_writers_emit_positional_octets:requires/3» «valid_enum_input?/3» at valid
  obtain ⟨⟨entries, rfl⟩, widths⟩ := enumWriterInput _ _ _ valid
  rcases widths with rfl | rfl | rfl <;>
    cases lookup : Term.mapLookup entries (.atom "value") <;>
    simp [Term.getMapKeys_single, lookup, «enum_width?/1», Erlang.erlang.«is_map/1»] at valid <;>
    rcases enumSelected _ valid with rfl | rfl | rfl | ⟨raw, rfl⟩ <;>
    unfold «enum_writers_emit_positional_octets:ensures/3» «enum_writers/3» <;>
    simp [«enum_reference/4», «half/1», Term.getMapKeys_single, lookup,
      Elixir.GridCodec.Lynx.Types.Side.«encode/1», Elixir.GridCodec.Lynx.Types.Side.«to_integer/1»,
      Elixir.GridCodec.Lynx.Types.Side16.«encode/1», Elixir.GridCodec.Lynx.Types.Side16.«to_integer/1»,
      Elixir.GridCodec.Lynx.Types.Side32.«encode/1», Elixir.GridCodec.Lynx.Types.Side32.«to_integer/1»,
      integerSegment]
  all_goals first | rewriteReference 1 | rewriteReference 2 | rewriteReference 4
  all_goals try rw [integerBits_single_octet]
  all_goals exact Erlang.erlang.«=:=/2_self» _

end GridCodecProofs
