defmodule GridCodec.Lynx.RecordTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.{MixedRecord, Record, SchemaWireProof}
  require Record

  @schema_wire SchemaWireProof.prepare(Record)
  @mixed_wire SchemaWireProof.prepare(MixedRecord)
  @record %Record{count: 0xFEDC, balance: -257, enabled: true}
  @wire <<5, 0, 0x34, 0x12, 0, 0, 2, 0, 0xDC, 0xFE, 0xFF, 0xFE, 1>>

  defp record_header(input) do
    GridCodec.Header.decode_for(
      input,
      Record.__template_id__(),
      Record.__schema_id__(),
      Record.__version__()
    )
  end

  defp rejected?({:error, _reason}), do: true
  defp rejected?(_outcome), do: false

  test "uses ordered payload widths from the compiled schema" do
    assert SchemaWireProof.segments(Record) ==
             {:ok, [{2, false, true}, {2, true, true}, {1, false, false}]}

    assert @mixed_wire == :general
    assert SchemaWireProof.segments(MixedRecord) == :general

    assert MixedRecord.encode(%MixedRecord{count: 42, label: "xy"}, header: false) ==
             {:ok, <<42, 2, ?x, ?y>>}
  end

  laws "generated encode", options: [maxRecDepth: 8192] do
    for dir <- SchemaWireProof.directories(@schema_wire), do: prelude(dir)
    # These wires use valid fields and never enter encode's error handling.
    cutoff &String.Chars.to_string/1
    cutoff &Kernel.inspect/1
    cutoff &ArgumentError.exception/1
    cutoff &Exception.message/1
    cutoff &Exception.normalize/3
    cutoff &GridCodec.ValidationError.field_from_argument_error/1

    law encode_emits_expected_wire_values,
      expects: Record.encode(@record) === {:ok, @wire},
      proof: SchemaWireProof.proof(@schema_wire, ~LEAN"rfl")
  end

  laws "generated decode", options: [maxRecDepth: 8192, maxHeartbeats: 500_000] do
    for dir <- SchemaWireProof.directories(@schema_wire), do: prelude(dir)
    cutoff &Kernel.inspect/1
    cutoff &Kernel.inspect/2
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1
    cutoff &Exception.normalize/3

    law decode_recovers_fields,
      expects: Record.decode(@wire) === {:ok, @record},
      proof: SchemaWireProof.proof(@schema_wire, ~LEAN"rfl")

    law legacy_payload_pads_absent_boolean,
      expects:
        Record.decode(<<4, 0, 0x34, 0x12, 0, 0, 1, 0, 0xDC, 0xFE, 0xFF, 0xFE>>) ===
          {:ok, %Record{count: 0xFEDC, balance: -257, enabled: nil}}

    law rejects_wrong_template,
      expects:
        Record.decode(<<5, 0, 0x35, 0x12, 0, 0, 2, 0, 0, 0, 0, 0, 0>>) ===
          {:error, {:template_id_mismatch, 0x1235, 0x1234}}

    law framed_codec_preserves_every_header_rejection(input),
      requires: is_binary(input) and rejected?(record_header(input)),
      expects: Record.decode(input) === record_header(input),
      proof: ~LEAN"""
      simp only [«framed_codec_preserves_every_header_rejection:requires/1», Lynx.Term.true,
        Lynx.Except.andAlso_eq_true] at requires
      have aligned := requires.1
      cases input <;> simp [Erlang.erlang.«is_binary/1»] at aligned
      rename_i bytes last shape
      by_cases zero : last = 0
      · subst last
        have rejected := requires.2
        simp only [«framed_codec_preserves_every_header_rejection:ensures/1», «record_header/1»,
          Elixir.GridCodec.Lynx.Record.«__template_id__/0», Elixir.GridCodec.Lynx.Record.«__schema_id__/0»,
          Elixir.GridCodec.Lynx.Record.«__version__/0», Elixir.GridCodec.Lynx.Record.«decode/1»,
          Elixir.GridCodec.Lynx.Record.«decode/2», Lynx.Except.pure_eq_ok, Lynx.Except.ok_bind] at rejected ⊢
        generalize Elixir.GridCodec.Header.«decode_for/4» (.bitstring bytes 0 shape)
          (.integer 4660) (.integer 0) (.integer 2) = outcome at rejected ⊢
        cases outcome <;> simp at rejected ⊢
        unfold «rejected?/1» at rejected
        split at rejected <;> simp_all
      · simp [zero] at aligned
      """
  end

  laws "generated getters", options: [maxRecDepth: 8192] do
    for dir <- SchemaWireProof.directories(@schema_wire), do: prelude(dir)

    law getters_read_the_same_fields,
      expects:
        Record.get(@wire, :count) === 0xFEDC and
          Record.get(@wire, :balance) === -257 and
          Record.get(@wire, :enabled) === true,
      proof: SchemaWireProof.proof(@schema_wire, ~LEAN"rfl")
  end

  laws "generated codec with a variable field", options: [maxRecDepth: 8192] do
    for dir <- SchemaWireProof.directories(@mixed_wire), do: prelude(dir)

    cutoff &String.Chars.to_string/1
    cutoff &Kernel.inspect/1
    cutoff &ArgumentError.exception/1
    cutoff &Exception.normalize/3

    law mixed_payload_decodes_fixed_and_variable_fields,
      expects:
        MixedRecord.decode(<<42, 2, ?x, ?y>>, header: false) ===
          {:ok, %MixedRecord{count: 42, label: "xy"}},
      proof: SchemaWireProof.proof(@mixed_wire, ~LEAN"rfl")
  end
end
