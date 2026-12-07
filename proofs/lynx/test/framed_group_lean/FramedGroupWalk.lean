module

public import GridCodecProofs
public import Elixir.ArgumentError
public import Elixir.String.Chars
public import Elixir.GridCodec.Group
public import Elixir.GridCodec.Lynx.FramedGroupTest
public import Erlang.program

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.FramedGroupWalk

open Lynx Term.Bitstring GridCodecProofs

/-! Byte-level specification of a length-prefixed group body. -/

def payload (bytes : List UInt8) : Term := .map [(.atom "payload", wireBytes bytes)]

/-- A walk either consumes every declared frame, leaving a tail, or stops at the
first frame whose header or payload is incomplete. -/
inductive Walk where
  | done (entries : List (List UInt8)) (tail : List UInt8)
  | stuck (remaining : Nat) (rest : List UInt8)

def Walk.cons (entry : List UInt8) : Walk → Walk
  | .done entries tail => .done (entry :: entries) tail
  | .stuck remaining rest => .stuck remaining rest

def walk : Nat → List UInt8 → Walk
  | 0, rest => .done [] rest
  | count + 1, [] => .stuck (count + 1) []
  | count + 1, [lo] => .stuck (count + 1) [lo]
  | count + 1, lo :: hi :: rest =>
    if lo.toNat + 256 * hi.toNat ≤ rest.length then
      (walk count (rest.drop (lo.toNat + 256 * hi.toNat))).cons
        (rest.take (lo.toNat + 256 * hi.toNat))
    else .stuck (count + 1) (lo :: hi :: rest)

/-! Diagnostics. -/

def text (s : String) : List UInt8 := s.toUTF8.data.toList

def digits (n : Int) : List UInt8 := Lynx.Conversions.signedRadix 10 n

def insufficient (remaining : Int) (rest : List UInt8) : List UInt8 :=
  text "Insufficient framed group data: " ++ digits remaining ++
    (text " entries remaining, " ++ (digits rest.length ++ text " bytes left"))

def tooShort (input : List UInt8) : List UInt8 :=
  text "Framed group binary too short: " ++
    (digits input.length ++ text " bytes, need at least 4")

/-- The fields `ArgumentError` defaults to, taken from its translated
`__struct__/1` so no proof restates the order of its entries. -/
def argumentErrorDefaults : List (Term × Term) :=
  match Elixir.ArgumentError.«__struct__/1» (Dispatcher.ofTable Erlang.program.fun_table 1) .nil with
  | .ok (.map entries) => entries
  | _ => []

/-- `ArgumentError.exception/1` puts the message into the defaults. -/
def argumentErrorMap (message : List UInt8) : Term :=
  .map (Lynx.Term.mapPut (.atom "message") (wireBytes message) argumentErrorDefaults)

/-- The generated exception constructor follows the keyword-list reduction on a binary message. -/
theorem argumentError_message (depth : Nat) (message : List UInt8) :
    Elixir.ArgumentError.«exception/1» (Dispatcher.ofTable Erlang.program.fun_table (depth + 1))
        (wireBytes message) = .ok (argumentErrorMap message) := by
  simp [argumentErrorMap, argumentErrorDefaults, wireBytes, Elixir.ArgumentError.«exception/1»,
    Elixir.ArgumentError.«__struct__/1», Elixir.Enum.«reduce/3»,
    Elixir.Enum.«-reduce/3-lists^foldl/2-/3».eq_def,
    Erlang.program.«Elixir.ArgumentError:-__struct__/1-fun-0-/2».pure,
    Elixir.ArgumentError.«-__struct__/1-fun-0-/2», Erlang.erlang.«is_list/1»,
    Erlang.erlang.«is_map/1», Erlang.erlang.«is_function/2», Erlang.maps.«update/3», Lynx.Term.mapPut, Lynx.Term.list]

/-- Reading fields of the exception sees its bindings, whatever their order. -/
theorem argumentError_keys (message : List UInt8) (keys : List Term) :
    Lynx.Term.getMapKeys keys (argumentErrorMap message) =
      Lynx.Term.getMapKeys keys (.map (GridCodecProofs.argumentErrorBindings (wireBytes message))) :=
  GridCodecProofs.keysOf _ _ (by
    intro q
    simp only [argumentErrorMap, argumentErrorDefaults, GridCodecProofs.argumentErrorBindings]
    simp [Elixir.ArgumentError.«__struct__/1», Elixir.Enum.«reduce/3»,
    Elixir.Enum.«-reduce/3-lists^foldl/2-/3».eq_def,
    Erlang.program.«Elixir.ArgumentError:-__struct__/1-fun-0-/2».pure,
    Elixir.ArgumentError.«-__struct__/1-fun-0-/2», Erlang.erlang.«is_list/1»,
    Erlang.erlang.«is_map/1», Erlang.erlang.«is_function/2», Erlang.maps.«update/3», Lynx.Term.mapPut, Lynx.Term.list, Lynx.Term.mapLookup_mapPut, GridCodecProofs.lookup_cons,
      GridCodecProofs.lookup_nil]
    repeat' split
    all_goals first | (simp_all; done) | rfl | (simp_all; rfl)) keys

theorem toString_integer (n : Int) :
    Elixir.String.Chars.«to_string/1» (.integer n) = .ok (wireBytes (digits n)) := rfl

theorem segment (bytes : List UInt8) :
    binarySegment (wireBytes bytes) (.atom "all") 8 = .ok (wireBytes bytes) :=
  binarySegment_aligned _

theorem join (left right : List UInt8) :
    append (wireBytes left) (wireBytes right) = .ok (wireBytes (left ++ right)) :=
  append_bytes left right

theorem insufficientPrefix :
    integerSegment
        (.integer 33213987989631693067883787898814906082102644543862507999857504288489236150816)
        (.integer 256) 1 false =
      .ok (wireBytes (text "Insufficient framed group data: ")) := by cbv

theorem insufficientMiddle :
    integerSegment (.integer 184949701907700754503025643221062198250458000416)
        (.integer 160) 1 false =
      .ok (wireBytes (text " entries remaining, ")) := by cbv

theorem insufficientEnd :
    integerSegment (.integer 39150658586258741819434612) (.integer 88) 1 false =
      .ok (wireBytes (text " bytes left")) := by cbv

theorem shortPrefix :
    integerSegment
        (.integer 124468720253597420107947087701585368650162652954890810505898449771351521824)
        (.integer 248) 1 false =
      .ok (wireBytes (text "Framed group binary too short: ")) := by cbv

theorem shortEnd :
    integerSegment (.integer 3101834741012590057413470519203283204449506528876306484)
        (.integer 184) 1 false =
      .ok (wireBytes (text " bytes, need at least 4")) := by cbv

/-! Shared wire facts. -/

theorem readByte (byte : UInt8) (rest : List UInt8) :
    matchInteger (wireBytes (byte :: rest)) (.integer 8) 1 false false =
      some (.integer byte.toNat, wireBytes rest) :=
  matchInteger_byte byte rest _

theorem shortInteger (bytes : List UInt8) (width : Int) (little : Bool)
    (short : (bytes.length : Int) * 8 < width) :
    matchInteger (wireBytes bytes) (.integer width) 1 false little = none := by
  have tooShort : ¬width.toNat ≤ bytes.length * 8 := by omega
  simp [matchInteger, wireBytes, toBits_length_aligned, ByteArray.size, tooShort]

theorem shortBinary (bytes : List UInt8) (width : Nat) (short : bytes.length < width) :
    matchBinary (wireBytes bytes) (.integer width) 8 = none := by
  have tooShort : ¬width * 8 ≤ bytes.length * 8 := by omega
  simp [matchBinary_eq_bitwise, wireBytes, toBits_length_aligned, ByteArray.size, tooShort]

theorem acceptsTail (bytes : List UInt8) :
    matchTail (wireBytes bytes) (.atom "all") 1 = true := by
  simp [wireBytes, matchTail, Nat.mod_one]

private theorem reverseOnto (input tail : List Term) :
    Erlang.lists.«reverse/2» (Term.list input) (Term.list tail) =
      .ok (Term.list (input.reverse ++ tail)) := by
  induction input generalizing tail with
  | nil => rfl
  | cons head rest ih =>
    simp only [Erlang.lists.«reverse/2», List.reverse_cons, List.append_assoc,
      List.singleton_append]
    exact ih (head :: tail)

theorem reverseList (input : List Term) :
    Erlang.lists.«reverse/1» (Term.list input) = .ok (Term.list input.reverse) := by
  rcases input with _ | ⟨a, _ | ⟨b, _ | ⟨c, rest⟩⟩⟩
  all_goals first | rfl | skip
  change Erlang.lists.«reverse/2» (Term.list (c :: rest)) (Term.list [b, a]) = _
  simpa only [List.reverse_cons, List.append_assoc, List.cons_append, List.nil_append] using
    reverseOnto (c :: rest) [b, a]

/-! The implementation. -/

abbrev observe : Term :=
  .function false "Elixir.GridCodec.Lynx.FramedGroupTest" "observe" 1 #[]

abbrev dispatch (depth : Nat) : Dispatcher := Dispatcher.ofTable Erlang.program.fun_table (depth + 1)

def implResult (acc : List Term) : Walk → Except Exception Term
  | .done entries tail =>
    .ok (.tuple #[Term.list (acc.reverse ++ entries.map payload), wireBytes tail])
  | .stuck remaining rest => .error (.error (argumentErrorMap (insufficient remaining rest)))

theorem implResult_cons (acc : List Term) (entry : List UInt8) (result : Walk) :
    implResult (payload entry :: acc) result = implResult acc (result.cons entry) := by
  cases result <;> simp [implResult, Walk.cons, List.reverse_cons, List.append_assoc]

theorem implementation (depth count : Nat) (bytes : List UInt8) (acc : List Term) :
    Elixir.GridCodec.Group.«decode_framed_entries/4» (dispatch depth) (wireBytes bytes)
        (.integer count) observe (Term.list acc) =
      implResult acc (walk count bytes) := by
  induction count generalizing bytes acc with
  | zero =>
    rw [Elixir.GridCodec.Group.«decode_framed_entries/4».eq_def]
    simp [reverseList, walk, implResult]
  | succ count ih =>
    rw [Elixir.GridCodec.Group.«decode_framed_entries/4».eq_def]
    have nonzero : Term.integer (Int.ofNat count.succ) ≠ .integer 0 := by
      intro equal
      exact Nat.succ_ne_zero count (Int.ofNat.inj (Term.integer.inj equal))
    dsimp only
    split <;> try contradiction
    rcases bytes with _ | ⟨lo, _ | ⟨hi, rest⟩⟩
    · simp [walk, implResult, insufficient, shortInteger [] 16 true (by decide), extract_none,
        toString_integer, byteSize_wireBytes, segment, join, insufficientPrefix,
        insufficientMiddle, insufficientEnd, argumentError_message, Except.bind, Int.natCast_add]
    · simp [walk, implResult, insufficient, shortInteger [lo] 16 true (by simp), extract_none,
        toString_integer, byteSize_wireBytes, segment, join, insufficientPrefix,
        insufficientMiddle, insufficientEnd, argumentError_message, Except.bind, Int.natCast_add]
    · let size := lo.toNat + 256 * hi.toNat
      have header := matchInteger_wireLE16 lo hi rest
      have castSize : (size : Int) = (lo.toNat : Int) + 256 * (hi.toNat : Int) := by simp [size]
      rw [← castSize] at header
      by_cases fits : size ≤ rest.length
      · have split := matchBinary_wireBytes rest size fits
        have next := ih (rest.drop size) (payload (rest.take size) :: acc)
        rw [implResult_cons] at next
        have enough : lo.toNat + 256 * hi.toNat ≤ rest.length := fits
        simp only [header, extract_some, acceptsTail, split, matchTail_wireBytes,
          Erlang.program.«Elixir.GridCodec.Lynx.FramedGroupTest:observe/1».pure]
        simp [Elixir.GridCodec.Lynx.FramedGroupTest.«observe/1», walk, enough,
          ← next, payload, size]
      · have split := shortBinary rest size (Nat.lt_of_not_ge fits)
        have short : ¬lo.toNat + 256 * hi.toNat ≤ rest.length := fits
        simp [header, extract_some, acceptsTail, split, extract_none, walk, short, implResult,
          insufficient, toString_integer, byteSize_wireBytes, segment, join, insufficientPrefix,
          insufficientMiddle, insufficientEnd, argumentError_message, Except.bind, Int.natCast_add]

/-! The reference. -/

def referenceResult : Walk → Term
  | .done entries tail =>
    .tuple #[.atom "ok", .tuple #[Term.list (entries.map payload), wireBytes tail]]
  | .stuck remaining rest => .tuple #[.atom "argument_error", wireBytes (insufficient remaining rest)]

theorem reference_insufficient (count : Int) (body : List UInt8) :
    Elixir.GridCodec.Lynx.FramedGroupTest.«insufficient/2» (wireBytes body) (.integer count) =
      .ok (.tuple #[.atom "argument_error", wireBytes (insufficient count body)]) := by
  simp [Elixir.GridCodec.Lynx.FramedGroupTest.«insufficient/2», insufficient,
    toString_integer, byteSize_wireBytes, segment, join, insufficientPrefix, insufficientMiddle,
    insufficientEnd, Except.bind]

theorem reference (count : Nat) (bytes : List UInt8) :
    Elixir.GridCodec.Lynx.FramedGroupTest.«reference_frames/2» (wireBytes bytes) (.integer count) =
      .ok (referenceResult (walk count bytes)) := by
  induction count generalizing bytes with
  | zero =>
    rw [Elixir.GridCodec.Lynx.FramedGroupTest.«reference_frames/2».eq_def]
    simp [walk, referenceResult]
  | succ count ih =>
    rw [Elixir.GridCodec.Lynx.FramedGroupTest.«reference_frames/2».eq_def]
    have nonzero : Term.integer (Int.ofNat count.succ) ≠ .integer 0 := by
      intro equal
      exact Nat.succ_ne_zero count (Int.ofNat.inj (Term.integer.inj equal))
    dsimp only
    split <;> try contradiction
    rcases bytes with _ | ⟨lo, _ | ⟨hi, rest⟩⟩
    · simp [walk, shortInteger [] 8 false (by decide), extract_none, reference_insufficient, referenceResult, Int.natCast_add]
    · simp [walk, readByte, shortInteger [] 8 false (by decide), extract_some, extract_none,
        reference_insufficient, referenceResult, Int.natCast_add]
    · let size := lo.toNat + 256 * hi.toNat
      by_cases fits : size ≤ rest.length
      · have enough : lo.toNat + 256 * hi.toNat ≤ rest.length := fits
        have entry : Erlang.erlang.«binary_part/3» (wireBytes rest) (.integer 0) (.integer size) =
            .ok (wireBytes (rest.take size)) := by
          simpa using binaryPart_wireBytes rest 0 size (by omega)
        have tail := binaryPart_wireBytes rest size (rest.length - size) (by omega)
        have remainder : ((rest.length : Int) - (size : Int)) = ((rest.length - size : Nat) : Int) := by
          omega
        have taken : (rest.drop size).take (rest.length - size) = rest.drop size := by
          exact List.take_of_length_le (by simp)
        rw [taken] at tail
        have castSize : (lo.toNat : Int) + 256 * (hi.toNat : Int) = (size : Int) := by simp [size]
        simp [readByte, extract_some, matchTail_wireBytes, byteSize_wireBytes, castSize, enough,
          remainder, tail, entry, ih, walk]
        rw [ite_eq_left enough]
        cases walk count (rest.drop size) <;> simp [referenceResult, Walk.cons, payload, size]
      · have short : ¬lo.toNat + 256 * hi.toNat ≤ rest.length := fits
        have castSize : (lo.toNat : Int) + 256 * (hi.toNat : Int) = (size : Int) := by simp [size]
        have shortInt : ¬(size : Int) ≤ (rest.length : Int) := by omega
        simp [readByte, extract_some, matchTail_wireBytes, byteSize_wireBytes, castSize, shortInt,
          walk, short, reference_insufficient, referenceResult, Int.natCast_add]

/-! The public parser and the law. -/

def u32 (a b c d : UInt8) : Nat :=
  a.toNat + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat

def expected : List UInt8 → Term
  | a :: b :: c :: d :: body => referenceResult (walk (u32 a b c d) body)
  | input => .tuple #[.atom "argument_error", wireBytes (tooShort input)]

theorem outcome_spec (depth : Nat) (input : List UInt8) :
    Elixir.GridCodec.Lynx.FramedGroupTest.«outcome/1» (dispatch depth) (wireBytes input) =
      .ok (expected input) := by
  rcases input with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, body⟩⟩⟩⟩
  all_goals try
    simp [Elixir.GridCodec.Lynx.FramedGroupTest.«outcome/1»,
      Elixir.GridCodec.Group.«parse_framed_with_rest!/2», expected, tooShort,
      shortInteger,
      extract_none, byteSize_wireBytes, toString_integer, segment, join, shortPrefix, shortEnd,
      argumentError_message, Lynx.Except.tryWith, ↓argumentError_keys, GridCodecProofs.argumentErrorBindings, Exception.classTerm,
      Exception.reason, Term.getMapKeys, Except.bind]
    done
  have count : ((a.toNat : Int) + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat) =
      ((u32 a b c d : Nat) : Int) := by simp [u32]
  have walked := implementation depth (u32 a b c d) body []
  simp only [Elixir.GridCodec.Lynx.FramedGroupTest.«outcome/1»,
    Elixir.GridCodec.Group.«parse_framed_with_rest!/2», matchInteger_wireLE32,
    extract_some, matchTail_wireBytes, count] at walked ⊢
  simp only [Term.list] at walked
  simp only [Lynx.Except.pure_eq_ok, Lynx.Except.ok_bind, walked]
  cases walked : walk (u32 a b c d) body <;>
    simp [walked, implResult, referenceResult, expected, Lynx.Except.tryWith, ↓argumentError_keys, GridCodecProofs.argumentErrorBindings,
      Exception.classTerm, Exception.reason, Term.getMapKeys]

theorem reference_spec (input : List UInt8) :
    Elixir.GridCodec.Lynx.FramedGroupTest.«reference/1» (wireBytes input) =
      .ok (expected input) := by
  rcases input with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, body⟩⟩⟩⟩
  all_goals try
    simp [Elixir.GridCodec.Lynx.FramedGroupTest.«reference/1», expected, tooShort, readByte,
      shortInteger [] 8 false (by decide), extract_some, extract_none, byteSize_wireBytes,
      toString_integer, segment, join, shortPrefix, shortEnd, Except.bind]
    done
  have count : ((a.toNat : Int) + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat) =
      ((u32 a b c d : Nat) : Int) := by simp [u32]
  simp [Elixir.GridCodec.Lynx.FramedGroupTest.«reference/1», expected, readByte, extract_some,
    matchTail_wireBytes, count, reference]

theorem law (depth : Nat) (input : List UInt8) :
    (do
      let actual ← Elixir.GridCodec.Lynx.FramedGroupTest.«outcome/1» (dispatch depth) (wireBytes input)
      let expected ← Elixir.GridCodec.Lynx.FramedGroupTest.«reference/1» (wireBytes input)
      Erlang.erlang.«=:=/2» actual expected) = .ok Term.true := by
  simp only [outcome_spec, reference_spec, Lynx.Except.ok_bind, Erlang.erlang.«=:=/2_self»]

end GridCodecProofs.FramedGroupWalk
