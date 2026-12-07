module

public import TypedFrameScan
public import TypedFrameWriter

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.TypedFrameBatch

open Lynx Term.Bitstring TypedFrameWriter
open Elixir.GridCodec.Lynx.TypedFramesTest

abbrev Entry := Nat × List UInt8

def entriesTerm (entries : List Entry) : Term :=
  Term.list (entries.map fun (tag, payload) => .tuple #[.integer tag, wireBytes payload])

def bodyBytes : Nat → List Entry → List UInt8
  | _, [] => []
  | sequence, (tag, payload) :: rest =>
    frameBytes sequence tag payload ++ bodyBytes (sequence + 1) rest

def frameData : Nat → List Entry → Term
  | _, [] => .nil
  | sequence, (tag, payload) :: rest =>
    .cons (wireBytes (frameBytes sequence tag payload)) (frameData (sequence + 1) rest)

def positions : Nat → List Entry → List Nat
  | _, [] => []
  | start, (_, payload) :: rest => start :: positions (start + 7 + payload.length) rest

def fits (entries : List Entry) : Prop :=
  ∀ entry ∈ entries, entry.2.length ≤ 65535

def packetBytes (entries : List Entry) : List UInt8 :=
  let body := bodyBytes 0 entries
  littleOctets (4 + body.length) 4 ++ littleOctets entries.length 4 ++ body

private theorem entriesTerm_cons (tag : Nat) (payload : List UInt8) (rest : List Entry) :
    entriesTerm ((tag, payload) :: rest) =
      .cons (.tuple #[.integer tag, wireBytes payload]) (entriesTerm rest) := rfl

private theorem wire_entries_domain (input : Term) :
    «wire_entries?/1» input = .ok Term.true → ∃ entries, input = entriesTerm entries ∧ fits entries := by
  induction input using Term.induct with
  | nil =>
    intro _
    exact ⟨[], rfl, by simp [fits]⟩
  | cons head tail _ ih =>
    intro accepted
    rw [«wire_entries?/1».eq_def] at accepted
    cases head with
    | tuple fields =>
      obtain ⟨fields⟩ := fields
      rcases fields with _ | ⟨tag, _ | ⟨payload, _ | ⟨extra, remaining⟩⟩⟩ <;>
        simp [Term.true, Lynx.Except.andAlso_eq_true] at accepted
      obtain ⟨⟨⟨⟨⟨integer, nonnegative⟩, _⟩, binary⟩, limit⟩, more⟩ := accepted
      obtain ⟨tag, rfl⟩ := natural _ integer nonnegative
      obtain ⟨payload, rfl⟩ := termBytes _ binary
      obtain ⟨rest, rfl, tailFits⟩ := ih more
      have headFits : payload.length ≤ 65535 := by
        simp [byteSize_wireBytes, Term.false] at limit
        omega
      refine ⟨(tag, payload) :: rest, (entriesTerm_cons tag payload rest).symm, ?_⟩
      intro entry member
      rcases List.mem_cons.mp member with rfl | later
      · exact headFits
      · exact tailFits entry later
    | _ => simp [Term.true] at accepted
  | _ =>
    intro accepted
    rw [«wire_entries?/1».eq_def] at accepted
    simp [Term.true] at accepted

private theorem list_count (entries : List Entry) :
    Erlang.erlang.«length/1» (entriesTerm entries) = .ok (.integer entries.length) := by
  induction entries with
  | nil => rfl
  | cons entry rest ih =>
    obtain ⟨tag, payload⟩ := entry
    simp [entriesTerm_cons, Erlang.erlang.«length/1», ih, Int.natCast_add]

private theorem emit_frames (sequence : Nat) (entries : List Entry) (valid : fits entries) :
    «frame_iodata/2» (entriesTerm entries) (.integer sequence) = .ok (frameData sequence entries) := by
  induction entries generalizing sequence with
  | nil => rfl
  | cons entry rest ih =>
    obtain ⟨tag, payload⟩ := entry
    have head := valid (tag, payload) List.mem_cons_self
    have tail : fits rest := fun entry member => valid entry (List.mem_cons_of_mem _ member)
    rw [entriesTerm_cons, «frame_iodata/2».eq_def]
    simp only []
    have next : (sequence : Int) + 1 = ((sequence + 1 : Nat) : Int) := by omega
    rw [frame_emits sequence tag payload head, Lynx.Except.ok_bind, Erlang.erlang.«+/2_integers»,
      Lynx.Except.ok_bind, next, ih (sequence + 1) tail]
    rfl

private theorem join_frames (sequence : Nat) (entries : List Entry) :
    Erlang.erlang.«iolist_to_binary/1» (frameData sequence entries) = .ok (wireBytes (bodyBytes sequence entries)) := by
  induction entries generalizing sequence with
  | nil => exact Erlang.erlang.iolist_to_binary_nil
  | cons entry rest ih =>
    obtain ⟨tag, payload⟩ := entry
    change Erlang.erlang.«iolist_to_binary/1»
      (.cons (wireBytes (frameBytes sequence tag payload)) (frameData (sequence + 1) rest)) =
        .ok (wireBytes (frameBytes sequence tag payload ++ bodyBytes (sequence + 1) rest))
    have head := Erlang.erlang.iolist_to_binary_binary ⟨(frameBytes sequence tag payload).toArray⟩
    have joined := Erlang.erlang.iolist_to_binary_join _ _ _ _ head (ih (sequence + 1))
    have bytes : (ByteArray.mk (frameBytes sequence tag payload).toArray) ++
        ⟨(bodyBytes (sequence + 1) rest).toArray⟩ =
        ⟨(frameBytes sequence tag payload ++ bodyBytes (sequence + 1) rest).toArray⟩ := by
      apply ByteArray.ext
      simp [ByteArray.data_append]
    rw [bytes] at joined
    exact joined

private theorem reference_body (sequence : Nat) (entries : List Entry) :
    «append_reference_frames/2» (entriesTerm entries) (.integer sequence) =
      .ok (wireBytes (bodyBytes sequence entries)) := by
  induction entries generalizing sequence with
  | nil => rfl
  | cons entry rest ih =>
    obtain ⟨tag, payload⟩ := entry
    rw [entriesTerm_cons, «append_reference_frames/2».eq_def]
    simp only []
    have next : (sequence : Int) + 1 = ((sequence + 1 : Nat) : Int) := by omega
    rw [reference_bytes, Lynx.Except.ok_bind, Erlang.erlang.«+/2_integers»,
      Lynx.Except.ok_bind, next, ih (sequence + 1), Lynx.Except.ok_bind]
    simp only [segmentBytes, Except.bind, appendBytes, bodyBytes]

private theorem frame_bytes_exact (entries : List Entry) (sequence : Nat) :
    «frame_bytes/1» (entriesTerm entries) = .ok (.integer (bodyBytes sequence entries).length) := by
  induction entries generalizing sequence with
  | nil => rfl
  | cons entry rest ih =>
    obtain ⟨tag, payload⟩ := entry
    rw [entriesTerm_cons, «frame_bytes/1».eq_def]
    simp only [byteSize_wireBytes, ih (sequence + 1), Erlang.erlang.«+/2_integers»,
      Lynx.Except.ok_bind, bodyBytes, frameBytes, littleOctets, List.length_append, List.length_cons,
      List.length_nil]
    congr 2

theorem encode_batch (entries : List Entry) (valid : fits entries)
    (representable : 4 + (bodyBytes 0 entries).length < 4294967296) :
    «encode_wire_entries/1» (entriesTerm entries) = .ok (wireBytes (packetBytes entries)) := by
  let body := bodyBytes 0 entries
  let count := entries.length
  let size := 4 + body.length
  have bodySize : (4 : Int) + (body.length : Int) = (size : Int) := by simp [size]
  have lengthWord : integerSegment (.integer size) (.integer 32) 1 true =
      .ok (wireBytes (littleOctets size 4)) := littleSegment size 4
  have countWord : integerSegment (.integer count) (.integer 32) 1 true =
      .ok (wireBytes (littleOctets count 4)) := littleSegment count 4
  have emit : «frame_iodata/2» (entriesTerm entries) (.integer 0) = .ok (frameData 0 entries) :=
    emit_frames 0 entries valid
  rw [«encode_wire_entries/1», list_count, Lynx.Except.ok_bind, emit, Lynx.Except.ok_bind,
    join_frames, Lynx.Except.ok_bind, byteSize_wireBytes, Lynx.Except.ok_bind,
    Erlang.erlang.«+/2_integers», Lynx.Except.ok_bind, bodySize]
  have within : ¬ (4294967295 : Int) < (size : Int) := by
    dsimp only [size, body]
    omega
  simp only [lengthWord, countWord, segmentBytes, appendBytes, Except.bind,
    Erlang.erlang.«>/2_integers», within, ite_false, Term.false, Lynx.Except.ok_bind,
    packetBytes, List.append_assoc, count, size, body]
  rfl

theorem encode_batch_rejects_overflow (entries : List Entry) (valid : fits entries)
    (oversized : 4294967295 < 4 + (bodyBytes 0 entries).length) :
    ∃ errorEntries, «encode_wire_entries/1» (entriesTerm entries) = .error (.error (.map errorEntries)) ∧
      ∀ q, Term.mapLookup errorEntries q = Term.mapLookup (GridCodecProofs.argumentErrorBindings
        (wireBytes "typed frame batch body exceeds 4294967295 bytes".toUTF8.data.toList)) q := by
  have emit : «frame_iodata/2» (entriesTerm entries) (.integer 0) = .ok (frameData 0 entries) :=
    emit_frames 0 entries valid
  have tooLarge : (4294967295 : Int) < 4 + ((bodyBytes 0 entries).length : Int) := by omega
  rw [«encode_wire_entries/1», list_count, Lynx.Except.ok_bind, emit, Lynx.Except.ok_bind,
    join_frames, Lynx.Except.ok_bind, byteSize_wireBytes, Lynx.Except.ok_bind,
    Erlang.erlang.«+/2_integers», Lynx.Except.ok_bind, Erlang.erlang.«>/2_integers»]
  simp only [tooLarge, ite_true, Term.true, Lynx.Except.ok_bind]
  refine ⟨_, rfl, ?_⟩
  simp only [GridCodecProofs.argumentErrorBindings]
  map_lookups

private theorem reference_packet (entries : List Entry) :
    «reference_batch/1» (entriesTerm entries) = .ok (wireBytes (packetBytes entries)) := by
  let body := bodyBytes 0 entries
  let size := 4 + body.length
  have bodySize : (4 : Int) + (body.length : Int) = (size : Int) := by simp [size]
  have div256 (n : Nat) : Erlang.erlang.«div/2» (.integer n) (.integer 256) =
      .ok (.integer (n / 256 : Nat)) := divide n 256 (by decide)
  have div65536 (n : Nat) : Erlang.erlang.«div/2» (.integer n) (.integer 65536) =
      .ok (.integer (n / 65536 : Nat)) := divide n 65536 (by decide)
  have div16777216 (n : Nat) : Erlang.erlang.«div/2» (.integer n) (.integer 16777216) =
      .ok (.integer (n / 16777216 : Nat)) := divide n 16777216 (by decide)
  have reference : «append_reference_frames/2» (entriesTerm entries) (.integer 0) =
      .ok (wireBytes body) := reference_body 0 entries
  rw [«reference_batch/1», reference, Lynx.Except.ok_bind, list_count, Lynx.Except.ok_bind,
    byteSize_wireBytes, Lynx.Except.ok_bind, Erlang.erlang.«+/2_integers», Lynx.Except.ok_bind,
    bodySize]
  simp only [div256, div65536, div16777216, octetSegment, segmentBytes, appendBytes,
    Lynx.Except.ok_bind, Except.bind]
  simp [packetBytes, littleOctets, Nat.div_div_eq_div_mul, size, body]

theorem batch_matches_reference (input : Term)
    (valid : «typed_frame_batch_writer_preserves_every_frame:requires/1» input = .ok Term.true) :
    «typed_frame_batch_writer_preserves_every_frame:ensures/1» input = .ok Term.true := by
  simp only [«typed_frame_batch_writer_preserves_every_frame:requires/1»,
    Term.true, Lynx.Except.andAlso_eq_true] at valid
  obtain ⟨entries, rfl, entriesFit⟩ := wire_entries_domain input valid.1
  have limit := valid.2
  have representable : 4 + (bodyBytes 0 entries).length < 4294967296 := by
    simp [frame_bytes_exact entries 0, Term.false] at limit
    omega
  rw [«typed_frame_batch_writer_preserves_every_frame:ensures/1», encode_batch _ entriesFit representable,
    Lynx.Except.ok_bind, reference_packet, Lynx.Except.ok_bind]
  exact Erlang.erlang.«=:=/2_self» _

private theorem scan_body (entries : List Entry) (sequence start : Nat) (valid : fits entries) :
    TypedFrameScan.offsets entries.length start (bodyBytes sequence entries) =
      .ok (positions start entries) := by
  induction entries generalizing sequence start with
  | nil => rfl
  | cons entry rest ih =>
    obtain ⟨tag, payload⟩ := entry
    have head := valid (tag, payload) (List.mem_cons_self)
    have tail : fits rest := fun entry inRest => valid entry (List.mem_cons_of_mem _ inRest)
    let suffix := bodyBytes (sequence + 1) rest
    have full : payload.length ≤ (payload ++ suffix).length := by simp
    have size := payload_length_exact payload.length head
    change TypedFrameScan.offsets (rest.length + 1) start
      (UInt8.ofNat sequence :: UInt8.ofNat (sequence / 256) ::
        UInt8.ofNat (sequence / 256 / 256) :: UInt8.ofNat (sequence / 256 / 256 / 256) ::
        UInt8.ofNat tag :: UInt8.ofNat payload.length :: UInt8.ofNat (payload.length / 256) ::
        (payload ++ suffix)) = _
    simp only [TypedFrameScan.offsets, size, full, ite_true, List.drop_left, positions]
    have scanned : TypedFrameScan.offsets rest.length (start + 7 + payload.length) suffix =
        .ok (positions (start + 7 + payload.length) rest) :=
      ih (sequence + 1) (start + 7 + payload.length) tail
    rw [scanned]
    rfl

/-- The production scanner returns the exact start positions of all emitted frames, in order. -/
theorem scan_frames (entries : List Entry) (sequence start : Nat) (valid : fits entries) :
    Elixir.GridCodec.Batch.TypedFrames.«build_offsets/4»
      (wireBytes (bodyBytes sequence entries)) (.integer entries.length) (.integer start) .nil =
      .ok (.tuple #[.atom "ok", Term.list ((positions start entries).map fun n : Nat => .integer n)]) := by
  have scan := TypedFrameScan.scanner_agrees entries.length start (bodyBytes sequence entries) []
  rw [scan_body entries sequence start valid] at scan
  exact scan

/-- A packed header word reads back modulo its wire width and leaves the suffix intact. -/
theorem read_word (value : Nat) (suffix : List UInt8) :
    matchInteger (wireBytes (littleOctets value 4 ++ suffix)) (.integer 32) 1 false true =
      some (.integer (value % 4294967296 : Nat), wireBytes suffix) := by
  let a := UInt8.ofNat value
  let b := UInt8.ofNat (value / 256)
  let c := UInt8.ofNat (value / 256 / 256)
  let d := UInt8.ofNat (value / 256 / 256 / 256)
  have word : a.toNat + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat =
      value % 4294967296 := by
    simp only [a, b, c, d, UInt8.toNat_ofNat']
    change value % 256 + 256 * (value / 256 % 256) +
      65536 * (value / 256 / 256 % 256) +
      16777216 * (value / 256 / 256 / 256 % 256) = value % 4294967296
    omega
  exact word ▸ matchInteger_wireLE32 a b c d suffix

private theorem count_le_body_length (entries : List Entry) (sequence : Nat) :
    entries.length ≤ (bodyBytes sequence entries).length := by
  induction entries generalizing sequence with
  | nil => simp
  | cons entry rest ih =>
    obtain ⟨tag, payload⟩ := entry
    have tail := ih (sequence + 1)
    simp [bodyBytes, frameBytes, littleOctets, List.length_append]
    omega

/-- Reading the emitted packet header recovers the exact body and count for every
representable batch, and an arbitrary following suffix lies outside its body. -/
theorem packet_sections (entries : List Entry) (suffix : List UInt8)
    (representable : 4 + (bodyBytes 0 entries).length < 4294967296) :
    let body := bodyBytes 0 entries
    let rest := body ++ suffix
    let afterSize := littleOctets entries.length 4 ++ rest
    matchInteger (wireBytes (packetBytes entries ++ suffix)) (.integer 32) 1 false true =
      some (.integer (4 + body.length : Nat), wireBytes afterSize) ∧
    matchInteger (wireBytes afterSize) (.integer 32) 1 false true =
      some (.integer entries.length, wireBytes rest) ∧
    Erlang.erlang.«binary_part/3» (wireBytes rest) (.integer 0) (.integer body.length) =
      .ok (wireBytes body) := by
  dsimp only
  let body := bodyBytes 0 entries
  have countFits : entries.length < 4294967296 := by
    have bound := count_le_body_length entries 0
    omega
  refine ⟨?_, ?_, ?_⟩
  · have size := read_word (4 + body.length) (littleOctets entries.length 4 ++ (body ++ suffix))
    have bound : 4 + body.length < 4294967296 := representable
    rw [Nat.mod_eq_of_lt bound] at size
    simpa only [packetBytes, List.append_assoc] using size
  · have count := read_word entries.length (body ++ suffix)
    simpa only [Nat.mod_eq_of_lt countFits] using count
  · have enough : 0 + body.length ≤ (body ++ suffix).length := by simp
    simpa only [Int.natCast_zero, List.drop_zero, List.take_left] using
      binaryPart_wireBytes (body ++ suffix) 0 body.length enough

theorem checked_batch_length (bytes : Term)
    (input : «typed_frame_batch_length_is_checked:requires/1» bytes = .ok Term.true) :
    «typed_frame_batch_length_is_checked:ensures/1» bytes = .ok Term.true := by
  simp only [«typed_frame_batch_length_is_checked:requires/1», Term.true,
    Lynx.Except.andAlso_eq_true] at input
  obtain ⟨integer, nonnegative⟩ := input
  cases bytes <;> simp [Erlang.erlang.«is_integer/1», Term.true, Term.false] at integer
  rename_i bytes
  by_cases fits : bytes ≤ 4294967291
  · have within : ¬ (4294967295 : Int) < bytes + 4 := by omega
    simp [«typed_frame_batch_length_is_checked:ensures/1», «batch_size_result/1»,
      «expected_batch_size/1», within, fits, Term.true, Term.false,
      Int.add_comm 4 bytes]
  · have oversized : (4294967295 : Int) < 4 + bytes := by omega
    simp [«typed_frame_batch_length_is_checked:ensures/1», «batch_size_result/1»,
      «expected_batch_size/1», Lynx.Except.tryWith, oversized, fits, Term.true, Term.false,
      Lynx.Exception.classTerm, Lynx.Exception.reason]
    rfl

end GridCodecProofs.TypedFrameBatch
