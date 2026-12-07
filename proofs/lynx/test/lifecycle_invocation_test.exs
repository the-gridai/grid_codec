defmodule GridCodec.Lynx.LifecycleInvocationTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.HookedOctet, as: Codec

  @header <<1::little-16, 413::little-16, 803::little-16, 7::little-16>>
  @metadata %{block_length: 1, template_id: 413, schema_id: 803, version: 7}

  defp encodings(decision) do
    input = %Codec{decision: decision, value: -1}

    {Codec.encode(input), Codec.encode(input, header: true), Codec.encode(input, header: false),
     Codec.new_binary(input)}
  end

  defp writer_reference(value) do
    framed = {:ok, <<@header::binary, value + 1>>}
    {framed, framed, {:ok, <<value>>}, framed}
  end

  defp refusals(reason) do
    framed = {:error, {reason, @metadata}}
    {framed, framed, {:error, {reason, nil}}, framed}
  end

  defp invalid_returns(reason) do
    framed = {:error, {:invalid_before_encode_return, {:invalid, reason, @metadata}}}
    unf = {:error, {:invalid_before_encode_return, {:invalid, reason, nil}}}
    {framed, framed, unf, framed}
  end

  laws "generated lifecycle writers", options: [maxRecDepth: 8192, maxHeartbeats: 1_000_000] do
    prelude "lean"
    postlude("lifecycle_writer_lean")
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1
    cutoff &Kernel.Utils.raise/1
    cutoff &IO.warn/1
    cutoff &Enum.to_list/1
    cutoff &Integer.parse/1
    cutoff &Kernel.struct/2
    termination_suffix &Codec.new_binary/1, ~LEAN"partial_fixpoint"
    cutoff &Exception.message/1
    cutoff &Exception.normalize/3
    cutoff &Kernel.inspect/1
    cutoff &Kernel.inspect/2
    cutoff &GridCodec.ValidationError.field_from_argument_error/1

    law before_encode_repairs_every_required_octet(value),
      requires: is_integer(value) and value >= 0 and value < 254,
      ensures: encodings({:write, value}) === writer_reference(value),
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 0
      intro extra
      simp only [Lynx.apply_eq]
      exact GridCodecProofs.LifecycleWriters.writes value requires _
      """

    law before_encode_preserves_every_rejection_reason(reason),
      ensures: encodings({:stop, reason}) === refusals(reason),
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 0
      intro extra
      simp only [Lynx.apply_eq]
      exact GridCodecProofs.LifecycleWriters.refuses reason _
      """

    law before_encode_rejects_invalid_returns_with_the_original_reason(reason),
      ensures: encodings({:invalid, reason}) === invalid_returns(reason),
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 0
      intro extra
      simp only [Lynx.apply_eq]
      exact GridCodecProofs.LifecycleWriters.invalid reason _
      """
  end

  defp decodings(value, origin, suffix) do
    payload = <<value, suffix::binary>>
    wire = <<@header::binary, payload::binary>>

    {observed(Codec.decode(wire)), observed(Codec.decode(wire, validate: :decoded)),
     observed(Codec.decode(payload, header: false)),
     observed(
       Codec.decode(payload,
         header: false,
         __gridcodec_header__: %{block_length: 1, source: origin}
       )
     )}
  end

  defp observed({:ok, %Codec{value: value, observed_header: header}}),
    do: {:ok, value, observed_header(header)}

  defp observed({:error, {:refused, header}}),
    do: {:error, {:refused, observed_header(header)}}

  defp observed({:error, {:invalid_after_decode_return, {:invalid, header}}}),
    do: {:error, {:invalid_after_decode_return, {:invalid, observed_header(header)}}}

  defp observed(other), do: other

  defp observed_header(%{
         block_length: length,
         template_id: template,
         schema_id: schema,
         version: version
       }),
       do: {:framed, length, template, schema, version}

  defp observed_header(other), do: other

  defp decoded_reference(42, header), do: {:error, {:refused, header}}

  defp decoded_reference(43, header) do
    {:error, {:invalid_after_decode_return, {:invalid, header}}}
  end

  defp decoded_reference(255, _header), do: {:error, {:required_field_absent, :value}}
  defp decoded_reference(value, header), do: {:ok, value, header}

  defp reader_reference(value, origin) do
    framed = decoded_reference(value, {:framed, 1, 413, 803, 7})

    {framed, framed, decoded_reference(value, nil),
     decoded_reference(value, %{block_length: 1, source: origin})}
  end

  laws "generated lifecycle readers", options: [maxRecDepth: 8192, maxHeartbeats: 1_000_000] do
    prelude "lean"
    postlude("lifecycle_reader_lean")
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1
    cutoff &Kernel.Utils.raise/1
    cutoff &IO.warn/1
    cutoff &Enum.uniq_by/2
    cutoff &Exception.message/1
    cutoff &Exception.normalize/3
    cutoff &Kernel.inspect/1
    cutoff &Kernel.inspect/2

    law after_decode_receives_headers_and_preserves_outcomes_for_every_octet(
          value,
          origin,
          suffix
        ),
        requires: is_binary(suffix) and is_integer(value) and value >= 0 and value <= 255,
        ensures: decodings(value, origin, suffix) === reader_reference(value, origin),
        proof: ~LEAN"exact GridCodecProofs.LifecycleReaders.checkAll value origin suffix requires"
  end
end
