defmodule GridCodec.Lynx.TranscoderTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.OctetTranscoder
  alias GridCodec.Lynx.OrderedOctets

  # Independent reference: payload octets follow the 8-byte header, 0xFF is null.
  defp octet(255), do: nil
  defp octet(byte), do: byte

  def fields(<<_::binary-size(8), lower, upper, _::binary>>),
    do: %{low: octet(lower), upper: {:boxed, octet(upper)}}

  def gated(:ok, result), do: result
  def gated(error, _result), do: error

  # The modes that do not consult source validation.
  def unvalidated(wire) do
    fields = fields(wire)

    OctetTranscoder.transcode(wire, validate: false) === {:ok, {:raw, fields}} and
      OctetTranscoder.transcode(wire, validate: :target) === {:ok, {:validated, fields}}
  end

  # The modes that gate on source validation; the default mode is `:source`.
  def gated_modes(wire) do
    fields = fields(wire)
    checked = OrderedOctets.validate_binary(wire)

    OctetTranscoder.transcode(wire, validate: :source) === gated(checked, {:ok, {:raw, fields}}) and
      OctetTranscoder.transcode(wire, validate: :both) ===
        gated(checked, {:ok, {:validated, fields}}) and
      OctetTranscoder.transcode(wire, validate: true) ===
        gated(checked, {:ok, {:validated, fields}}) and
      OctetTranscoder.transcode(wire) === gated(checked, {:ok, {:raw, fields}})
  end

  # Current header: block length 2, template 506, schema 113, version 1.
  @header <<2::little-16, 506::little-16, 113::little-16, 1::little-16>>

  test "the transcoder follows its policy on the BEAM" do
    {:ok, wire} = OrderedOctets.encode(%OrderedOctets{lower: 1, upper: 2})
    assert OctetTranscoder.transcode(wire) == {:ok, {:raw, %{low: 1, upper: {:boxed, 2}}}}

    assert OctetTranscoder.transcode(wire, validate: true) ==
             {:ok, {:validated, %{low: 1, upper: {:boxed, 2}}}}
  end

  laws "transcoder", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("transcoder_lean")
    cutoff &Kernel.inspect/1
    cutoff &ArgumentError.exception/1

    law unvalidated_modes_map_every_framed_binary(wire),
      requires: is_binary(wire) and byte_size(wire) >= 10,
      expects: unvalidated(wire),
      proof: ~LEAN"""
      cases wire <;>
        simp [«unvalidated_modes_map_every_framed_binary:requires/1», Erlang.erlang.«is_binary/1»]
          at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨bytes⟩⟩
      simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size] at requires
      have long : 10 ≤ bytes.length := by
        have short : ¬ (bytes.length : Int) < 10 := fun less => requires (Int.compare_eq_lt.mpr less)
        omega
      match bytes, long with
      | h0 :: h1 :: h2 :: h3 :: h4 :: h5 :: h6 :: h7 :: a :: b :: rest, _ =>
        exact GridCodecProofs.Transcoder.unvalidated h0 h1 h2 h3 h4 h5 h6 h7 a b rest
      """

    law source_validation_gates_codec_binaries(payload),
      requires: is_binary(payload) and byte_size(payload) >= 2,
      expects: gated_modes(@header <> payload),
      proof: ~LEAN"exact GridCodecProofs.Transcoder.gatedLaw payload requires"
  end
end
