module

public import GridCodecProofs
public import Elixir.GridCodec.Batch.TypedFrames

@[expose] public section

set_option maxRecDepth 8192

namespace GridCodecProofs.TypedFrameAccess

open Lynx Term.Bitstring

/-- The production getter invokes the selected decoder on exactly the payload bytes.
The equation also covers callback errors and results that fail the success match. -/
theorem get_calls_frame_decoder (dispatch : Dispatcher) (batch tags block : Term) (codec : String)
    (count index : Nat) (positions : Array Term) (leading payload suffix : List UInt8)
    (a b c d tag lo hi : UInt8)
    (inBounds : index < count)
    (position : positions[index]? = some (.integer leading.length))
    (length : (payload.length : Int) = (lo.toNat : Int) + 256 * hi.toNat)
    (header : Term.getMapKeys [.atom "__struct__", .atom "num_entries"] batch =
      [.atom "Elixir.GridCodec.Batch.TypedFrames", .integer count])
    (structTag : Term.getMapKeys [.atom "__struct__"] batch =
      [.atom "Elixir.GridCodec.Batch.TypedFrames"])
    (indexField : Term.getMapKeys [.atom "frame_offsets"] batch = [.tuple positions])
    (wireField : Term.getMapKeys [.atom "binary"] batch =
      [wireBytes (leading ++ (a :: b :: c :: d :: tag :: lo :: hi :: (payload ++ suffix)))])
    (typesField : Term.getMapKeys [.atom "tag_to_spec"] batch = [tags])
    (lookup : Erlang.maps.«find/2» (.integer tag.toNat) tags =
      .ok (.tuple #[.atom "ok", .tuple #[.integer tag.toNat, .atom codec, block]])) :
    Elixir.GridCodec.Batch.TypedFrames.«get/2» dispatch batch (.integer index) =
      (do
        let reply ← Erlang.erlang.«apply/3» dispatch (.atom codec) (.atom "decode")
          (Term.list [wireBytes payload, Term.list [.tuple #[.atom "header", .atom "false"]]])
        match reply with
        | .tuple ⟨[.atom "ok", decoded]⟩ =>
          .ok (.tuple #[.atom "ok", .tuple #[
            .integer ((a.toNat : Int) + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat),
            .integer tag.toNat, decoded]])
        | other => .error (.error (.tuple #[.atom "badmatch", other]))) := by
  have positive : ¬(index : Int) < 0 := by omega
  have below : ¬(count : Int) ≤ (index : Int) := by omega
  have tupleGet : Erlang.erlang.«element/2» (.integer ((index : Int) + 1)) (.tuple positions) =
      .ok (.integer leading.length) := by
    have oneBased : (1 : Int) ≤ (index : Int) + 1 := by omega
    simp [Erlang.erlang.«element/2», oneBased, position]
  have seqRead := matchInteger_wireLE32 a b c d (tag :: lo :: hi :: (payload ++ suffix))
  have tagRead : matchInteger (wireBytes (tag :: lo :: hi :: (payload ++ suffix)))
      (.integer 8) 1 false false =
      some (.integer tag.toNat, wireBytes (lo :: hi :: (payload ++ suffix))) :=
    matchInteger_byte tag _ _
  have lenRead := matchInteger_wireLE16 lo hi (payload ++ suffix)
  rw [← length] at lenRead
  have tagTail : matchTail (wireBytes (payload ++ suffix)) (.atom "all") 1 = true := by
    simp [wireBytes, matchTail, Nat.mod_one]
  rw [Elixir.GridCodec.Batch.TypedFrames.«get/2»]
  simp [header, structTag, indexField, wireField, typesField, positive, below, tupleGet,
    matchBinary_byte_prefix, seqRead, tagRead, lenRead, tagTail, matchTail_wireBytes, extract_some,
    lookup] <;> rfl

end GridCodecProofs.TypedFrameAccess
