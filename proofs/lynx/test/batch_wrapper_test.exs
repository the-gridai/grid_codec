defmodule GridCodec.Lynx.BatchWrapperTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Batch
  alias GridCodec.Batch.TypedFrames
  alias GridCodec.Group

  @specs [{1, GridCodec.Lynx.OctetRecord, 2}, {2, GridCodec.Lynx.OrderedOctets, 2}]

  def padded(count, size, binary),
    do: Batch.wrap(%Group{binary: binary, num_in_group: count, block_length: size}, @specs)

  def framed(count, binary),
    do: Batch.wrap_typed_frames(%TypedFrames{binary: binary, num_entries: count}, @specs)

  test "the wrapper delegates on the BEAM" do
    assert Batch.count(padded(3, 2, <<>>)) == 3
    assert Batch.wire_size(framed(0, <<1, 2>>)) == 2
    assert Batch.get(framed(1, <<>>), 1) == {:error, {:index_out_of_bounds, 1, 1}}
  end

  laws "batch wrapper", options: [maxRecDepth: 8192] do
    prelude "lean"
    cutoff_impls(Enumerable, except: [List])

    law wrappers_record_strategy_and_tag_maps(count, size, binary),
      expects:
        (
          tags = %{1 => GridCodec.Lynx.OctetRecord, 2 => GridCodec.Lynx.OrderedOctets}
          modules = %{GridCodec.Lynx.OctetRecord => 1, GridCodec.Lynx.OrderedOctets => 2}
          left = padded(count, size, binary)
          right = framed(count, binary)

          Batch.strategy(left) === :padded_union and Batch.strategy(right) === :typed_frames and
            left.tag_to_module === tags and right.tag_to_module === tags and
            left.module_to_tag === modules and right.module_to_tag === modules and
            left.type_specs === @specs and right.type_specs === @specs
        ),
      proof: ~LEAN"""
      refine ⟨40, fun depth deep => ?_⟩
      obtain ⟨k, rfl⟩ : ∃ k, depth = k + 40 := ⟨depth - 40, by omega⟩
      rfl
      """

    law counts_and_sizes_come_from_the_selected_strategy(count, size, binary),
      requires: is_integer(count) and is_integer(size) and is_binary(binary),
      expects:
        Batch.count(padded(count, size, binary)) === count and
          Batch.count(framed(count, binary)) === count and
          Batch.wire_size(padded(count, size, binary)) === 4 + count * size and
          Batch.wire_size(framed(count, binary)) === byte_size(binary),
      proof: ~LEAN"""
      cases count <;>
        simp [«counts_and_sizes_come_from_the_selected_strategy:requires/3», Erlang.erlang.«is_integer/1»]
          at requires
      rename_i n
      cases size <;> simp at requires
      rename_i width
      cases binary <;> simp [Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      refine ⟨40, fun depth deep => ?_⟩
      obtain ⟨k, rfl⟩ : ∃ k, depth = k + 40 := ⟨depth - 40, by omega⟩
      let specs := Lynx.Term.list
        [.tuple #[.integer 1, .atom "Elixir.GridCodec.Lynx.OctetRecord", .integer 2],
          .tuple #[.integer 2, .atom "Elixir.GridCodec.Lynx.OrderedOctets", .integer 2]]
      have built (name : String) (names : name = "-wrap/2-fun-0-" ∨ name = "-wrap/2-fun-1-" ∨
          name = "-wrap_typed_frames/2-fun-0-" ∨ name = "-wrap_typed_frames/2-fun-1-") :
          ∃ m, Elixir.Map.«new/2» (Lynx.Dispatcher.ofTable Erlang.program.fun_table (k + 40)) specs
            (.function false "Elixir.GridCodec.Batch" name 1 #[]) = .ok m := by
        rcases names with rfl | rfl | rfl | rfl <;> exact ⟨_, rfl⟩
      obtain ⟨tags, tagsBuilt⟩ := built _ (.inl rfl)
      obtain ⟨modules, modulesBuilt⟩ := built _ (.inr (.inl rfl))
      obtain ⟨frameTags, frameTagsBuilt⟩ := built _ (.inr (.inr (.inl rfl)))
      obtain ⟨frameModules, frameModulesBuilt⟩ := built _ (.inr (.inr (.inr rfl)))
      dsimp only [specs] at tagsBuilt modulesBuilt frameTagsBuilt frameModulesBuilt
      simp [Lynx.apply, «counts_and_sizes_come_from_the_selected_strategy:ensures/3», «padded/3»,
        «framed/2», Elixir.GridCodec.Batch.«wrap/2», Elixir.GridCodec.Batch.«wrap_typed_frames/2»,
        Elixir.GridCodec.Batch.«count/1», Elixir.GridCodec.Batch.«wire_size/1»,
        Elixir.GridCodec.Group.«count/1», Elixir.GridCodec.Group.«total_size/1»,
        Elixir.GridCodec.Batch.TypedFrames.«count/1», Elixir.GridCodec.Batch.TypedFrames.«wire_size/1»,
        Lynx.Term.getMapKeys, tagsBuilt, modulesBuilt, frameTagsBuilt, frameModulesBuilt,
        Erlang.erlang.«byte_size/1», Erlang.erlang.«=:=/2_self»]
      """

    law out_of_range_reads_report_the_count(count, size, binary, index),
      requires: is_integer(count) and is_integer(index) and (index < 0 or index >= count),
      expects:
        Batch.get(padded(count, size, binary), index) ===
          {:error, {:index_out_of_bounds, index, count}} and
          Batch.get(framed(count, binary), index) ===
            {:error, {:index_out_of_bounds, index, count}},
      proof: ~LEAN"""
      cases count <;>
        simp [«out_of_range_reads_report_the_count:requires/4», Erlang.erlang.«is_integer/1»]
          at requires
      rename_i n
      cases index <;> simp at requires
      rename_i i
      refine ⟨40, fun depth deep => ?_⟩
      obtain ⟨k, rfl⟩ : ∃ k, depth = k + 40 := ⟨depth - 40, by omega⟩
      let specs := Lynx.Term.list
        [.tuple #[.integer 1, .atom "Elixir.GridCodec.Lynx.OctetRecord", .integer 2],
          .tuple #[.integer 2, .atom "Elixir.GridCodec.Lynx.OrderedOctets", .integer 2]]
      have built (name : String) (names : name = "-wrap/2-fun-0-" ∨ name = "-wrap/2-fun-1-" ∨
          name = "-wrap_typed_frames/2-fun-0-" ∨ name = "-wrap_typed_frames/2-fun-1-") :
          ∃ m, Elixir.Map.«new/2» (Lynx.Dispatcher.ofTable Erlang.program.fun_table (k + 40)) specs
            (.function false "Elixir.GridCodec.Batch" name 1 #[]) = .ok m := by
        rcases names with rfl | rfl | rfl | rfl <;> exact ⟨_, rfl⟩
      obtain ⟨tags, tagsBuilt⟩ := built _ (.inl rfl)
      obtain ⟨modules, modulesBuilt⟩ := built _ (.inr (.inl rfl))
      obtain ⟨frameTags, frameTagsBuilt⟩ := built _ (.inr (.inr (.inl rfl)))
      obtain ⟨frameModules, frameModulesBuilt⟩ := built _ (.inr (.inr (.inr rfl)))
      dsimp only [specs] at tagsBuilt modulesBuilt frameTagsBuilt frameModulesBuilt
      simp [Lynx.apply, «out_of_range_reads_report_the_count:ensures/4», «padded/3»,
        «framed/2», Elixir.GridCodec.Batch.«wrap/2», Elixir.GridCodec.Batch.«wrap_typed_frames/2»,
        Elixir.GridCodec.Batch.«get/2», Elixir.GridCodec.Group.«get_entry/2»,
        Elixir.GridCodec.Batch.TypedFrames.«get/2»,
        Lynx.Term.getMapKeys, tagsBuilt, modulesBuilt, frameTagsBuilt, frameModulesBuilt]
      rcases requires with negative | ⟨_, beyond⟩
      · simp [negative]
      · have notNegative : ¬i < 0 := by omega
        simp [notNegative, beyond]
      """
  end
end
