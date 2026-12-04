defmodule GridCodec.Lynx.BreakingRulesTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Breaking.Issue
  alias GridCodec.Breaking.Rules.{Source, Wire}
  alias GridCodec.Schema.Parser.Schema

  @empty %{added: %{}, removed: %{}, changed: []}

  # A diff between two schemas whose declarations all match.
  def header_diff(old, new) do
    %{structs: @empty, enums: @empty, types: @empty, schema: %{old: old, new: new}}
  end

  def syntax_issues(old, new, path) do
    if old != nil and new != nil and old != new do
      [
        %Issue{
          rule: :WIRE_SYNTAX_VERSION_CHANGED,
          category: :wire,
          message:
            "Schema @syntax version changed from #{old} to #{new}. " <>
              "Consumers on older parsers may fail to read the file.",
          path: path,
          location: %{}
        }
      ]
    else
      []
    end
  end

  def schema_id_issues(old, new, path) do
    if old.id != nil and new.id != nil and old.id != new.id do
      [
        %Issue{
          rule: :SOURCE_SCHEMA_ID_CHANGED,
          category: :source,
          message: "Schema ID changed from #{old.id} to #{new.id}.",
          path: path,
          location: %{schema: new.name || old.name}
        }
      ]
    else
      []
    end
  end

  test "the header rules agree with the references on the BEAM" do
    old = %Schema{syntax: 1, id: 7, name: :events}
    new = %Schema{syntax: 2, id: 8}
    diff = header_diff(old, new)
    assert Wire.check(diff, "p") == syntax_issues(1, 2, "p")
    assert Source.check(diff, "p") == schema_id_issues(old, new, "p")
    assert Wire.check(header_diff(old, old), "p") == []
  end

  laws "breaking header rules", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("breaking_rules_lean")
    cutoff_impls(Enumerable, except: [List, Map])
    # Messages interpolate integers and atoms only.
    cutoff_impls(String.Chars, except: [Integer, Atom, BitString])
    cutoff &Kernel.inspect/1
    cutoff &Kernel.inspect/2
    cutoff &Exception.normalize/3
    cutoff &IO.warn/1
    # Only changed declarations reach the per-declaration differs and sizes.
    cutoff &GridCodec.Breaking.Differ.diff_fields/2
    cutoff &GridCodec.Breaking.Differ.diff_groups/2
    cutoff &GridCodec.Breaking.Differ.diff_batches/2
    cutoff &GridCodec.Breaking.Differ.diff_enum_values/2
    cutoff &GridCodec.Breaking.WireSizes.resolve/2
    # Enum.reverse/1 only ever sees the issue list.
    cutoff &Range.to_list/1

    law syntax_changes_are_wire_issues(old, new, path),
      requires: (is_nil(old) or is_integer(old)) and (is_nil(new) or is_integer(new)),
      expects:
        Wire.check(header_diff(%Schema{syntax: old}, %Schema{syntax: new}), path) ===
          syntax_issues(old, new, path),
      proof: ~LEAN"""
      simp only [«syntax_changes_are_wire_issues:requires/3», Lynx.Term.true,
        Lynx.Except.andAlso_eq_true] at requires
      have rest (dispatcher : Lynx.Dispatcher) (issues old new : Lynx.Term) :
          (do
            let issues ← Elixir.GridCodec.Breaking.Rules.Wire.«check_structs/3» dispatcher issues
              (GridCodecProofs.BreakingRules.headerDiff old new) path
            let issues ← Elixir.GridCodec.Breaking.Rules.Wire.«check_enums/3» dispatcher issues
              (GridCodecProofs.BreakingRules.headerDiff old new) path
            let issues ← Elixir.GridCodec.Breaking.Rules.Wire.«check_custom_types/3» dispatcher issues
              (GridCodecProofs.BreakingRules.headerDiff old new) path
            Elixir.Enum.«reverse/1» dispatcher issues) =
            Elixir.Enum.«reverse/1» dispatcher issues := by
        simp only [GridCodecProofs.BreakingRules.Wire.structs, GridCodecProofs.BreakingRules.Wire.enums,
          GridCodecProofs.BreakingRules.Wire.types, Lynx.Except.ok_bind]
      rcases GridCodecProofs.BreakingRules.nilOrInteger old requires.1 with rfl | ⟨a, rfl⟩ <;>
        rcases GridCodecProofs.BreakingRules.nilOrInteger new requires.2 with rfl | ⟨b, rfl⟩
      all_goals
        apply GridCodecProofs.at_depth 4
        intro extra
        simp only [Lynx.apply]
        generalize Lynx.Dispatcher.ofTable Erlang.program.fun_table (extra + 4) = dispatcher
        simp only [«syntax_changes_are_wire_issues:ensures/3»,
          GridCodecProofs.BreakingRules.header_diff, Lynx.Except.pure_eq_ok, Lynx.Except.ok_bind,
          Elixir.GridCodec.Breaking.Rules.Wire.«check/2», rest]
      case inr.inr =>
        by_cases same : a = b
        · subst same
          cbv
        · simp only [«syntax_issues/3»]
          cbv
          simp [same, GridCodecProofs.BreakingRules.text, Lynx.Term.true,
            GridCodecProofs.BreakingRules.segment, Lynx.Term.Bitstring.integerSegment,
            Lynx.Term.Bitstring.append_bits, GridCodecProofs.BreakingRules.bind_ok,
            GridCodecProofs.BreakingRules.reverse_one, GridCodecProofs.BreakingRules.integer_ne_nil,
            Erlang.erlang.«=:=/2_self»]
      all_goals cbv
      """

    law schema_id_changes_are_source_issues(old_id, new_id, old_name, new_name, path),
      requires:
        (is_nil(old_id) or is_integer(old_id)) and (is_nil(new_id) or is_integer(new_id)) and
          is_atom(old_name) and is_atom(new_name),
      expects:
        Source.check(
          header_diff(%Schema{id: old_id, name: old_name}, %Schema{id: new_id, name: new_name}),
          path
        ) ===
          schema_id_issues(
            %Schema{id: old_id, name: old_name},
            %Schema{id: new_id, name: new_name},
            path
          ),
      proof: ~LEAN"""
      simp only [«schema_id_changes_are_source_issues:requires/5», Lynx.Term.true,
        Lynx.Except.andAlso_eq_true] at requires
      obtain ⟨⟨⟨oldId, newId⟩, _⟩, _⟩ := requires
      have rest (dispatcher : Lynx.Dispatcher) (issues old new : Lynx.Term) :
          (do
            let issues ← Elixir.GridCodec.Breaking.Rules.Source.«check_struct_renames/3» dispatcher issues
              (GridCodecProofs.BreakingRules.headerDiff old new) path
            let issues ← Elixir.GridCodec.Breaking.Rules.Source.«check_field_renames/3» dispatcher issues
              (GridCodecProofs.BreakingRules.headerDiff old new) path
            let issues ← Elixir.GridCodec.Breaking.Rules.Source.«check_field_default_changes/3» dispatcher
              issues (GridCodecProofs.BreakingRules.headerDiff old new) path
            let issues ← Elixir.GridCodec.Breaking.Rules.Source.«check_field_made_required/3» dispatcher
              issues (GridCodecProofs.BreakingRules.headerDiff old new) path
            let issues ← Elixir.GridCodec.Breaking.Rules.Source.«check_enum_renames/3» dispatcher issues
              (GridCodecProofs.BreakingRules.headerDiff old new) path
            let issues ← Elixir.GridCodec.Breaking.Rules.Source.«check_enum_value_renames/3» dispatcher issues
              (GridCodecProofs.BreakingRules.headerDiff old new) path
            let issues ← Elixir.GridCodec.Breaking.Rules.Source.«check_type_renames/3» dispatcher issues
              (GridCodecProofs.BreakingRules.headerDiff old new) path
            Elixir.Enum.«reverse/1» dispatcher issues) =
            Elixir.Enum.«reverse/1» dispatcher issues := by
        simp only [GridCodecProofs.BreakingRules.Source.structRenames,
          GridCodecProofs.BreakingRules.Source.fieldRenames,
          GridCodecProofs.BreakingRules.Source.fieldDefaultChanges,
          GridCodecProofs.BreakingRules.Source.fieldMadeRequired,
          GridCodecProofs.BreakingRules.Source.enumRenames,
          GridCodecProofs.BreakingRules.Source.enumValueRenames,
          GridCodecProofs.BreakingRules.Source.typeRenames, Lynx.Except.ok_bind]
      rcases GridCodecProofs.BreakingRules.nilOrInteger old_id oldId with rfl | ⟨a, rfl⟩ <;>
        rcases GridCodecProofs.BreakingRules.nilOrInteger new_id newId with rfl | ⟨b, rfl⟩
      all_goals
        apply GridCodecProofs.at_depth 4
        intro extra
        simp only [Lynx.apply]
        generalize Lynx.Dispatcher.ofTable Erlang.program.fun_table (extra + 4) = dispatcher
        simp only [«schema_id_changes_are_source_issues:ensures/5»,
          GridCodecProofs.BreakingRules.header_diff,
          Lynx.Except.pure_eq_ok, Lynx.Except.ok_bind, Elixir.GridCodec.Breaking.Rules.Source.«check/2»,
          rest]
      case inr.inr =>
        by_cases same : a = b
        · subst same
          cbv
        · simp only [«schema_id_issues/3»]
          cbv
          simp [same, GridCodecProofs.BreakingRules.text, Lynx.Term.true,
            GridCodecProofs.BreakingRules.segment, Lynx.Term.Bitstring.integerSegment,
            Lynx.Term.Bitstring.append_bits, GridCodecProofs.BreakingRules.bind_ok,
            GridCodecProofs.BreakingRules.integer_ne_nil, Lynx.Term.getMapKeys_single,
            GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil, Lynx.Term.compareExact_eq_atom]
          by_cases isFalse :
              Lynx.Term.compareExact (new_name.fuel (.atom "false")) new_name (.atom "false") = .eq <;>
            by_cases isNil :
              Lynx.Term.compareExact (new_name.fuel (.atom "nil")) new_name (.atom "nil") = .eq <;>
            simp [isFalse, isNil, GridCodecProofs.BreakingRules.reverse_one, Erlang.erlang.«=:=/2_self»]
      all_goals cbv
      """
  end
end
