defmodule GridCodec.Lynx.TypedFramesTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Batch.TypedFrames

  @empty_body_claiming_one_frame <<4, 0, 0, 0, 1, 0, 0, 0>>
  defp empty_body_claiming_one_frame(suffix), do: @empty_body_claiming_one_frame <> suffix

  defp at_index(count, index, binary, offsets, specs, tags) do
    batch = %TypedFrames{
      num_entries: count,
      binary: binary,
      frame_offsets: offsets,
      type_specs: specs,
      tag_to_spec: tags
    }

    TypedFrames.get(batch, index)
  end

  require GridCodec.Batch.TypedFrames.Wire, as: Wire

  defp frame(sequence, tag, payload), do: Wire.frame(sequence, tag, payload)

  defp positional_octets(sequence, tag, payload) do
    length = byte_size(payload)

    <<sequence::8, div(sequence, 256)::8, div(sequence, 65_536)::8, div(sequence, 16_777_216)::8,
      tag::8, length::8, div(length, 256)::8, payload::binary>>
  end

  defp outcome(payload) do
    try do
      {:encoded, frame(0, 0, payload)}
    catch
      :error, %ArgumentError{message: message} -> {:argument_error, message}
    end
  end

  defp overflow_reason(payload) do
    length = Integer.to_string(byte_size(payload))
    {:argument_error, <<"TypedFrames payload length ", length::binary, " exceeds u16 max (65535)">>}
  end

  defp wire_entries?([]), do: true

  defp wire_entries?([{tag, payload} | rest]) do
    is_integer(tag) and tag >= 0 and tag <= 255 and
      is_binary(payload) and byte_size(payload) <= 65_535 and wire_entries?(rest)
  end

  defp wire_entries?(_), do: false

  defp frame_bytes([]), do: 0
  defp frame_bytes([{_tag, payload} | rest]), do: 7 + byte_size(payload) + frame_bytes(rest)

  defp batch_size_result(bytes) do
    try do
      {:ok, Wire.batch_size(bytes)}
    catch
      :error, %ArgumentError{message: message} -> {:argument_error, message}
    end
  end

  defp expected_batch_size(bytes) do
    if bytes <= 4_294_967_291 do
      {:ok, bytes + 4}
    else
      {:argument_error, "typed frame batch body exceeds 4294967295 bytes"}
    end
  end

  defp frame_iodata([], _sequence), do: []

  defp frame_iodata([{tag, payload} | rest], sequence) do
    [frame(sequence, tag, payload) | frame_iodata(rest, sequence + 1)]
  end

  defp encode_wire_entries(entries), do: Wire.batch(length(entries), frame_iodata(entries, 0))

  defp append_reference_frames([], _sequence), do: <<>>

  defp append_reference_frames([{tag, payload} | rest], sequence) do
    <<positional_octets(sequence, tag, payload)::binary,
      append_reference_frames(rest, sequence + 1)::binary>>
  end

  defp reference_batch(entries) do
    body = append_reference_frames(entries, 0)
    count = length(entries)
    length = 4 + byte_size(body)

    <<length::8, div(length, 256)::8, div(length, 65_536)::8, div(length, 16_777_216)::8,
      count::8, div(count, 256)::8, div(count, 65_536)::8, div(count, 16_777_216)::8,
      body::binary>>
  end

  laws "typed-frame wire format", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("typed_frame_lean")

    cutoff &:erlang.list_to_tuple/1
    cutoff &Map.new/2

    law typed_frame_writer_emits_positional_octets(sequence, tag, payload),
      requires:
        is_integer(sequence) and sequence >= 0 and sequence <= 4_294_967_295 and
          is_integer(tag) and tag >= 0 and tag <= 255 and
          is_binary(payload) and byte_size(payload) <= 65_535,
      expects: frame(sequence, tag, payload) === positional_octets(sequence, tag, payload),
      proof: ~LEAN"exact GridCodecProofs.TypedFrameWriter.emits sequence tag payload requires"

    law typed_frame_writer_rejects_every_oversized_payload(payload),
      requires: is_binary(payload) and byte_size(payload) > 65_535,
      expects: outcome(payload) === overflow_reason(payload),
      proof: ~LEAN"exact GridCodecProofs.TypedFrameWriter.overflow payload requires"

    law typed_frame_batch_writer_preserves_every_frame(entries),
      requires: wire_entries?(entries) and frame_bytes(entries) <= 4_294_967_291,
      expects: encode_wire_entries(entries) === reference_batch(entries),
      proof: ~LEAN"exact GridCodecProofs.TypedFrameBatch.batch_matches_reference entries requires"

    law typed_frame_batch_length_is_checked(bytes),
      requires: is_integer(bytes) and bytes >= 0,
      expects: batch_size_result(bytes) === expected_batch_size(bytes),
      proof: ~LEAN"exact GridCodecProofs.TypedFrameBatch.checked_batch_length bytes requires"

    law typed_frames_reject_every_short_header(input, type_specs),
      requires: is_binary(input) and byte_size(input) < 8,
      expects:
        TypedFrames.decode(input, type_specs) ===
          {:error, {:insufficient_data, byte_size(input), 8}},
      proof: ~LEAN"""
      cases input <;>
        simp [«typed_frames_reject_every_short_header:requires/2», Erlang.erlang.«is_binary/1»] at requires
      rename_i bytes last valid
      have aligned : last = 0 := by
        by_cases aligned : last = 0
        · exact aligned
        · simp [aligned] at requires
      subst last
      have short : (bytes.size : Int) < 8 := by
        simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
      simp [«typed_frames_reject_every_short_header:ensures/2»,
        Elixir.GridCodec.Batch.TypedFrames.«decode/2»,
        Erlang.erlang.«byte_size/1», short, Lynx.Term.true, Erlang.erlang.«=:=/2»]
      """

    law typed_frames_reject_invalid_body_size,
      expects:
        TypedFrames.decode(<<3::little-32, 0::little-32>>, []) ===
          {:error, {:invalid_body_size, 3}}

    law typed_frames_reject_frames_outside_the_body(suffix),
      requires: is_binary(suffix),
      expects:
        TypedFrames.decode(empty_body_claiming_one_frame(suffix), []) ===
          {:error, :truncated_frame},
      proof: ~LEAN"""
      open Lynx Lynx.Term.Bitstring GridCodecProofs Elixir.GridCodec.Batch.TypedFrames in
      exact (by
        cases suffix <;>
          simp [«typed_frames_reject_frames_outside_the_body:requires/1», Erlang.erlang.«is_binary/1»]
            at requires
        rename_i bytes last valid
        by_cases aligned : last = 0
        · subst last
          rcases bytes with ⟨⟨tail⟩⟩
          let header : List UInt8 := [4, 0, 0, 0, 1, 0, 0, 0]
          have bytesEq : «empty_body_claiming_one_frame/1» (wireBytes tail) =
              .ok (wireBytes (header ++ tail)) := by
            unfold «empty_body_claiming_one_frame/1»
            have segment : integerSegment (.integer 0x0400000001000000) (.integer 64) 1 false =
                .ok (wireBytes header) := rfl
            have tailSegment : binarySegment (wireBytes tail) (.atom "all") 8 =
                .ok (wireBytes tail) := binarySegment_aligned _
            rw [segment, tailSegment]
            exact append_bytes header tail
          have decode : «decode/2» (wireBytes (header ++ tail)) .nil =
              .ok (.tuple #[.atom "error", .atom "truncated_frame"]) :=
            TypedFrameScan.decoder_rejects 4 0 0 0 1 0 0 0 tail .nil (.atom "truncated_frame") (by
              change TypedFrameScan.rejection 4 1 tail = _
              simp [TypedFrameScan.rejection, TypedFrameScan.offsets])
          change «typed_frames_reject_frames_outside_the_body:ensures/1» (wireBytes tail) = _
          unfold «typed_frames_reject_frames_outside_the_body:ensures/1»
          rw [bytesEq, Lynx.Except.ok_bind, decode, Lynx.Except.ok_bind]
          rfl
        · simp [aligned] at requires)
      """

    law typed_frames_reject_payloads_outside_the_body,
      expects:
        TypedFrames.decode(<<11::little-32, 1::little-32, 0::little-32, 0, 1::little-16, 42>>, []) ===
          {:error, :truncated_frame},
      proof: ~LEAN"cbv"

    law typed_frames_reject_unaccounted_declared_bytes,
      expects:
        TypedFrames.decode(<<5::little-32, 0::little-32, 42>>, []) ===
          {:error, :unexpected_frame_data},
      proof: ~LEAN"cbv"
  end

  laws "invalid typed-frame indices" do
    cutoff &Map.fetch!/2

    law typed_frames_reject_invalid_indices(count, index, binary, offsets, specs, tags),
      requires: is_integer(count) and is_integer(index) and (index < 0 or index >= count),
      expects:
        at_index(count, index, binary, offsets, specs, tags) ===
          {:error, {:index_out_of_bounds, index, count}},
      proof: ~LEAN"""
      cases count <;> cases index <;>
        simp [«typed_frames_reject_invalid_indices:requires/6», Erlang.erlang.«is_integer/1»] at requires
      rename_i count index
      refine ⟨0, fun depth _ => ?_⟩
      change «typed_frames_reject_invalid_indices:ensures/6» (Lynx.Dispatcher.ofTable [] depth)
        (.integer count) (.integer index) binary offsets specs tags = _
      by_cases negative : index < 0
      · simp [«typed_frames_reject_invalid_indices:ensures/6», «at_index/6»,
          Elixir.GridCodec.Batch.TypedFrames.«get/2», Lynx.Term.getMapKeys, negative]
      · have outside := requires (Int.le_of_not_gt negative)
        simp [«typed_frames_reject_invalid_indices:ensures/6», «at_index/6»,
          Elixir.GridCodec.Batch.TypedFrames.«get/2», Lynx.Term.getMapKeys, negative, outside]
      """
  end
end
