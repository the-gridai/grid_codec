defmodule GridCodec.Lynx.DispatchTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.OctetDispatch
  alias GridCodec.Lynx.OctetRecord
  alias GridCodec.Lynx.OrderedOctets

  # Independent reference: the registered {schema_id, template_id} pairs.
  def registered(0, 0x1235), do: {:ok, OctetRecord}
  def registered(113, 506), do: {:ok, OrderedOctets}
  def registered(_schema, _template), do: :error

  # Schema and template IDs as written in the header: u16 LE at octets 4 and 2.
  def key(<<_, _, template::little-16, schema::little-16, _::binary>>), do: {schema, template}

  # The header version: u16 LE at octet 6.
  def version(<<_, _, _, _, _, _, version::little-16, _::binary>>), do: version

  def newer?(wire) do
    {schema, template} = key(wire)
    registered(schema, template) !== :error and version(wire) > 1
  end

  def unknown?(wire) do
    {schema, template} = key(wire)
    registered(schema, template) === :error
  end

  test "dispatch routes on the BEAM" do
    assert OctetDispatch.lookup(113, 506) == {:ok, OrderedOctets}
    assert OctetDispatch.lookup(113, 507) == :error

    assert OctetDispatch.decode(<<2::little-16, 9::little-16, 113::little-16, 1::little-16>>) ==
             {:error, :unknown_message}
  end

  laws "dispatch", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("dispatch_lean")
    cutoff &Kernel.inspect/1
    cutoff &ArgumentError.exception/1

    law lookup_finds_exactly_the_registered_pairs(schema, template),
      requires: is_integer(schema) and is_integer(template),
      expects: OctetDispatch.lookup(schema, template) === registered(schema, template),
      proof: ~LEAN"""
      cases schema <;> cases template <;>
        simp [«lookup_finds_exactly_the_registered_pairs:requires/2», Erlang.erlang.«is_integer/1»]
          at requires
      rename_i s t
      by_cases first : s = 113 ∧ t = 506
      · obtain ⟨rfl, rfl⟩ := first
        rfl
      by_cases second : s = 0 ∧ t = 4661
      · obtain ⟨rfl, rfl⟩ := second
        rfl
      simp [«lookup_finds_exactly_the_registered_pairs:ensures/2»,
        Elixir.GridCodec.Lynx.OctetDispatch.«lookup/2», Elixir.Map.«get/3», Elixir.Map.«get/2»,
        Lynx.Term.getMapKeys, «registered/2», GridCodecProofs.Dispatch.pairExact, first, second]
      split
      · rename_i zero tag
        cases zero; cases tag
        exact absurd ⟨rfl, rfl⟩ second
      · rename_i schema tag
        cases schema; cases tag
        exact absurd ⟨rfl, rfl⟩ first
      · rfl
      """

    law unknown_pairs_are_rejected(wire),
      requires: is_binary(wire) and byte_size(wire) >= 8 and unknown?(wire),
      expects: OctetDispatch.decode(wire) === {:error, :unknown_message},
      proof: ~LEAN"exact GridCodecProofs.Dispatch.unknownLaw wire requires"

    law newer_versions_are_rejected(wire),
      requires: is_binary(wire) and byte_size(wire) >= 8 and newer?(wire),
      expects: OctetDispatch.decode(wire) === {:error, {:version_too_new, version(wire), 1}},
      proof: ~LEAN"exact GridCodecProofs.Dispatch.newerLaw wire requires"
  end
end
