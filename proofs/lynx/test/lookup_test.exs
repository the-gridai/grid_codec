defmodule GridCodec.Lynx.LookupTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lookup

  def listing(side),
    do: %{
      name: :by_side,
      source: {:group, :items},
      into: :list,
      keys: [],
      filters: [{:eq, :side, side}]
    }

  def keyed,
    do: %{name: :by_id, source: {:group, :items}, into: :map, keys: [{:all, :id}], filters: []}

  def maps?([]), do: true
  def maps?([entry | rest]), do: is_map(entry) and maps?(rest)
  def maps?(_), do: false

  def kept([], _side), do: []

  def kept([entry | rest], side) do
    if Map.get(entry, :side) == side, do: [entry | kept(rest, side)], else: kept(rest, side)
  end

  def indexed([], acc), do: acc
  def indexed([entry | rest], acc), do: indexed(rest, Map.put(acc, Map.get(entry, :id), entry))

  test "lookups agree with the references on the BEAM" do
    entries = [%{id: 1, side: :buy}, %{id: 2, side: :sell}, %{id: 1, side: :sell}]
    assert Lookup.build_group(entries, listing(:sell)) == {:ok, kept(entries, :sell)}
    assert Lookup.build_group(entries, keyed()) == {:ok, indexed(entries, %{})}
    assert indexed(entries, %{}) == %{1 => %{id: 1, side: :sell}, 2 => %{id: 2, side: :sell}}
  end

  laws "lookups", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("lookup_lean")
    cutoff_impls(Enumerable, except: [List])
    cutoff &GridCodec.Group.stream/1
    cutoff &GridCodec.Batch.stream/1

    law filtered_lists_keep_matching_entries_in_order(entries, side),
      requires: maps?(entries),
      ensures: Lookup.build_group(entries, listing(side)) === {:ok, kept(entries, side)},
      proof: ~LEAN"""
      refine ⟨1, fun depth deep => ?_⟩
      obtain ⟨k, rfl⟩ : ∃ k, depth = k + 1 := ⟨depth - 1, by omega⟩
      simp only [Lynx.apply]
      exact GridCodecProofs.Lookup.listingLaw k entries side requires
      """

    law keyed_maps_keep_the_last_entry_per_key(entries),
      requires: maps?(entries),
      ensures: Lookup.build_group(entries, keyed()) === {:ok, indexed(entries, %{})},
      proof: ~LEAN"""
      refine ⟨1, fun depth deep => ?_⟩
      obtain ⟨k, rfl⟩ : ∃ k, depth = k + 1 := ⟨depth - 1, by omega⟩
      simp only [Lynx.apply]
      exact GridCodecProofs.Lookup.keyedLaw k entries requires
      """
  end
end
