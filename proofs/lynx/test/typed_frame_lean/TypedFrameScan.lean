module

public import GridCodecProofs
public import Elixir.GridCodec.Batch.TypedFrames
public import Erlang.lists

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.TypedFrameScan

open Lynx Term.Bitstring GridCodecProofs

/-- Read each payload length from the sixth and seventh octets of a frame.
The count and body must be exhausted at the same time. -/
def offsets : Nat → Nat → List UInt8 → Except String (List Nat)
  | 0, _, [] => .ok []
  | 0, _, _ :: _ => .error "unexpected_frame_data"
  | count + 1, current, _ :: _ :: _ :: _ :: _ :: lo :: hi :: rest =>
    let size := lo.toNat + 256 * hi.toNat
    if size ≤ rest.length then
      (offsets count (current + 7 + size) (rest.drop size)).map (current :: ·)
    else
      .error "truncated_frame"
  | _ + 1, _, _ => .error "truncated_frame"

def render (acc : List Term) : Except String (List Nat) → Term
  | .ok positions => .tuple #[.atom "ok", Term.list (acc.reverse ++ positions.map (fun n => .integer n))]
  | .error reason => .tuple #[.atom "error", .atom reason]

private theorem render_cons (acc : List Term) (current : Nat) (result : Except String (List Nat)) :
    render (.integer current :: acc) result = render acc (result.map (current :: ·)) := by
  cases result <;> simp [render, Except.map, List.reverse_cons, List.append_assoc]

private theorem reverseOnto (input tail : List Term) :
    Erlang.lists.«reverse/2» (Term.list input) (Term.list tail) =
      .ok (Term.list (input.reverse ++ tail)) := by
  induction input generalizing tail with
  | nil => rfl
  | cons head rest ih =>
    simp only [Erlang.lists.«reverse/2», List.reverse_cons, List.append_assoc, List.singleton_append]
    exact ih (head :: tail)

private theorem reverseList (input : List Term) :
    Erlang.lists.«reverse/1» (Term.list input) = .ok (Term.list input.reverse) := by
  rcases input with _ | ⟨a, _ | ⟨b, _ | ⟨c, rest⟩⟩⟩
  all_goals first | rfl | skip
  change Erlang.lists.«reverse/2» (Term.list (c :: rest)) (Term.list [b, a]) = _
  simpa only [List.reverse_cons, List.append_assoc, List.cons_append, List.nil_append] using
    reverseOnto (c :: rest) [b, a]

private theorem acceptsTail (bytes : List UInt8) :
    matchTail (wireBytes bytes) (.atom "all") 1 = true := by
  simp [wireBytes, matchTail, Nat.mod_one]

private theorem readByte (byte : UInt8) (rest : List UInt8) :
    matchInteger (wireBytes (byte :: rest)) (.integer 8) 1 false false =
      some (.integer byte.toNat, wireBytes rest) :=
  matchInteger_byte byte rest _

private theorem shortInteger (bytes : List UInt8) (width : Int) (little : Bool)
    (short : (bytes.length : Int) * 8 < width) :
    matchInteger (wireBytes bytes) (.integer width) 1 false little = none := by
  have tooShort : ¬width.toNat ≤ bytes.length * 8 := by omega
  simp [matchInteger, wireBytes, toBits_length_aligned, ByteArray.size, tooShort]

private theorem shortBinary (bytes : List UInt8) (width : Nat) (short : bytes.length < width) :
    matchBinary (wireBytes bytes) (.integer width) 8 = none := by
  have tooShort : ¬width * 8 ≤ bytes.length * 8 := by omega
  simp [matchBinary_eq_bitwise, wireBytes, toBits_length_aligned, ByteArray.size, tooShort]

/-- Equality with the byte-level specification for every body and natural entry count.
The accumulator is an arbitrary list of offsets already seen, in reverse order. -/
theorem scanner_agrees (count current : Nat) (bytes : List UInt8) (acc : List Term) :
    Elixir.GridCodec.Batch.TypedFrames.«build_offsets/4» (wireBytes bytes)
        (.integer count) (.integer current) (Term.list acc) =
      .ok (render acc (offsets count current bytes)) := by
  induction count generalizing current bytes acc with
  | zero =>
    cases bytes with
    | nil =>
      rw [Elixir.GridCodec.Batch.TypedFrames.«build_offsets/4»]
      have ends : matchEnd (wireBytes []) = true := rfl
      simp [ends, reverseList, offsets, render]
    | cons b rest =>
      rw [Elixir.GridCodec.Batch.TypedFrames.«build_offsets/4»]
      simp [offsets, render, matchEnd, wireBytes, bitSize, ByteArray.size]
  | succ count ih =>
    change Elixir.GridCodec.Batch.TypedFrames.«build_offsets/4» (wireBytes bytes)
      (.integer (Int.ofNat (Nat.succ count))) (.integer current) (Term.list acc) = _
    rw [Elixir.GridCodec.Batch.TypedFrames.«build_offsets/4»]
    dsimp only
    have nonzero : Term.integer (Int.ofNat count.succ) ≠ .integer 0 := by
      intro equal
      exact Nat.succ_ne_zero count (Int.ofNat.inj (Term.integer.inj equal))
    split <;> try contradiction
    split <;> try contradiction
    rcases bytes with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, _ | ⟨tag, _ | ⟨lo, _ | ⟨hi, rest⟩⟩⟩⟩⟩⟩⟩
    · simp [offsets, render, shortInteger [] 32 true (by decide), extract_none]
    · simp [offsets, render, shortInteger [a] 32 true (by simp), extract_none]
    · simp [offsets, render, shortInteger [a, b] 32 true (by simp), extract_none]
    · simp [offsets, render, shortInteger [a, b, c] 32 true (by simp), extract_none]
    · simp [offsets, render, matchInteger_wireLE32 a b c d [], shortInteger [] 8 false (by decide),
        extract_some, extract_none]
    · simp [offsets, render, matchInteger_wireLE32 a b c d [tag], readByte tag [],
        shortInteger [] 16 true (by decide), extract_some, extract_none]
    · simp [offsets, render, matchInteger_wireLE32 a b c d [tag, lo], readByte tag [lo],
        shortInteger [lo] 16 true (by simp), extract_some, extract_none]
    · let size := lo.toNat + 256 * hi.toNat
      have payloadLength := matchInteger_wireLE16 lo hi rest
      have castSize : (size : Int) = (lo.toNat : Int) + 256 * (hi.toNat : Int) := by simp [size]
      rw [← castSize] at payloadLength
      simp only [matchInteger_wireLE32 a b c d (tag :: lo :: hi :: rest),
        readByte tag (lo :: hi :: rest), payloadLength, extract_some, acceptsTail]
      by_cases fits : size ≤ rest.length
      · have split := matchBinary_wireBytes rest size fits
        have next := ih (current + 7 + size) (rest.drop size) (.integer current :: acc)
        rw [render_cons] at next
        have previous : Int.ofNat count.succ - 1 = ↑count := by
          change ((count + 1 : Nat) : Int) - 1 = ↑count
          omega
        have advance : (current : Int) + (7 + (size : Int)) = ↑(current + 7 + size) := by omega
        simp only [split, extract_some, matchTail_wireBytes, Erlang.erlang.«+/2_integers»,
          Erlang.erlang.«-/2_integers», Lynx.Except.ok_bind, previous, advance]
        have enough : lo.toNat + 256 * hi.toNat ≤ rest.length := fits
        simpa only [offsets, ite_eq_left enough] using next
      · have split := shortBinary rest size (Nat.lt_of_not_ge fits)
        have short : ¬lo.toNat + 256 * hi.toNat ≤ rest.length := fits
        simp [split, extract_none, offsets, short, render]

/-- Unsigned little-endian value of the four header octets. -/
def u32 (a b c d : UInt8) : Nat :=
  a.toNat + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat

/-- The wire error reason for a batch with a complete eight-byte header. -/
def rejection (body count : Nat) (rest : List UInt8) : Option Term :=
  let size := body - 4
  if body < 4 then some (.tuple #[.atom "invalid_body_size", .integer body])
  else if rest.length < size then
    some (.tuple #[.atom "insufficient_data", .integer rest.length, .integer size])
  else
    match offsets count 8 (rest.take size) with
    | .error reason => some (.atom reason)
    | .ok _ => none

private theorem read32 (a b c d : UInt8) (rest : List UInt8) :
    matchInteger (wireBytes (a :: b :: c :: d :: rest)) (.integer 32) 1 false true =
      some (.integer (u32 a b c d), wireBytes rest) := by
  simpa [u32] using matchInteger_wireLE32 a b c d rest

/-- The public decoder rejects every malformed body with the specified reason.
Bytes beyond its declared section never enter the scan. -/
theorem decoder_rejects (a b c d e f g h : UInt8) (rest : List UInt8) (specs reason : Term)
    (failure : rejection (u32 a b c d) (u32 e f g h) rest = some reason) :
    Elixir.GridCodec.Batch.TypedFrames.«decode/2»
        (wireBytes (a :: b :: c :: d :: e :: f :: g :: h :: rest)) specs =
      .ok (.tuple #[.atom "error", reason]) := by
  let body := u32 a b c d
  let count := u32 e f g h
  let size := body - 4
  have bodyWord : matchInteger (wireBytes (a :: b :: c :: d :: e :: f :: g :: h :: rest))
      (.integer 32) 1 false true =
      some (.integer body, wireBytes (e :: f :: g :: h :: rest)) := read32 a b c d _
  have countWord : matchInteger (wireBytes (e :: f :: g :: h :: rest)) (.integer 32) 1 false true =
      some (.integer count, wireBytes rest) := read32 e f g h _
  have long : ¬((a :: b :: c :: d :: e :: f :: g :: h :: rest).length : Int) < 8 := by
    simp only [List.length_cons, Int.natCast_succ]
    omega
  change rejection body count rest = some reason at failure
  rw [Elixir.GridCodec.Batch.TypedFrames.«decode/2»]
  simp only [byteSize_wireBytes, Erlang.erlang.«</2_integers», ite_eq_right long,
    Lynx.Except.ok_bind]
  simp [bodyWord, countWord, extract_some, matchTail_wireBytes, byteSize_wireBytes,
    Lynx.Term.true, Lynx.Term.false]
  by_cases small : body < 4
  · have negative : (body : Int) - 4 < 0 := by omega
    simp [rejection, small] at failure
    simp [negative, ← failure]
  · have nonnegative : ¬(body : Int) - 4 < 0 := by omega
    have castSize : (size : Int) = (body : Int) - 4 := Int.ofNat_sub (by omega)
    by_cases short : rest.length < size
    · have shortInt : (rest.length : Int) < (body : Int) - 4 := by omega
      simp [rejection, small, show rest.length < body - 4 from short] at failure
      simp [nonnegative, shortInt]
      rw [← failure, ← castSize]
    · have enoughInt : ¬(rest.length : Int) < (body : Int) - 4 := by omega
      have part := binaryPart_wireBytes rest 0 size (by omega)
      simp only [Int.natCast_zero, List.drop_zero, castSize] at part
      have scan := scanner_agrees count 8 (rest.take size) []
      simp only [Term.list] at scan
      cases scanned : offsets count 8 (rest.take size) with
      | ok positions =>
        have result : offsets count 8 (rest.take (body - 4)) = .ok positions := scanned
        simp [rejection, small, show ¬rest.length < body - 4 from short, result] at failure
      | error reported =>
        have result : offsets count 8 (rest.take (body - 4)) = .error reported := scanned
        simp [rejection, small, show ¬rest.length < body - 4 from short, result] at failure
        simp [scanned, render] at scan
        simp [nonnegative, enoughInt, part, scan, ← failure]

/-- The leading frame has a full header and its entire declared payload. -/
def completeFrame : List UInt8 → Prop
  | _ :: _ :: _ :: _ :: _ :: lo :: hi :: rest => lo.toNat + 256 * hi.toNat ≤ rest.length
  | _ => False

/-- An accepted scan emits exactly the declared number of strictly ordered offsets.
Every offset points to a complete frame within the supplied body. -/
theorem offsets_layout (count current : Nat) (bytes : List UInt8) (positions : List Nat)
    (accepted : offsets count current bytes = .ok positions) :
    positions.length = count ∧ positions.Pairwise (· < ·) ∧
      ∀ index ∈ positions, current ≤ index ∧ completeFrame (bytes.drop (index - current)) := by
  induction count generalizing current bytes positions with
  | zero =>
    cases bytes <;> simp [offsets] at accepted
    subst positions
    simp
  | succ count ih =>
    rcases bytes with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, _ | ⟨tag, _ | ⟨lo, _ | ⟨hi, rest⟩⟩⟩⟩⟩⟩⟩
    all_goals try solve | simp [offsets] at accepted
    let size := lo.toNat + 256 * hi.toNat
    by_cases fits : size ≤ rest.length
    · have enough : lo.toNat + 256 * hi.toNat ≤ rest.length := fits
      simp only [offsets, ite_eq_left enough] at accepted
      change (offsets count (current + 7 + size) (rest.drop size)).map (current :: ·) =
        .ok positions at accepted
      cases scanned : offsets count (current + 7 + size) (rest.drop size) with
      | error reason =>
        simp [scanned, Except.map] at accepted
      | ok later =>
        simp [scanned, Except.map] at accepted
        subst positions
        obtain ⟨length, ordered, valid⟩ := ih _ _ _ scanned
        refine ⟨by simp [length], List.pairwise_cons.mpr ⟨?_, ordered⟩, ?_⟩
        · intro index member
          have after := (valid index member).1
          omega
        · intro index member
          rcases List.mem_cons.mp member with same | laterMember
          · subst index
            simpa [completeFrame] using fits
          · obtain ⟨after, frame⟩ := valid index laterMember
            refine ⟨by omega, ?_⟩
            have delta : index - current = 7 + (size + (index - (current + 7 + size))) := by
              omega
            rw [delta, ← List.drop_drop]
            change completeFrame (rest.drop (size + (index - (current + 7 + size))))
            rwa [List.drop_drop] at frame
    · have short : ¬lo.toNat + 256 * hi.toNat ≤ rest.length := fits
      simp [offsets, short] at accepted

end GridCodecProofs.TypedFrameScan
