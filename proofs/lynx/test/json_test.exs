defmodule GridCodec.Lynx.JsonTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Json
  alias GridCodec.Lynx.{JsonEcho, OctetRecord}

  # A field is read from its atom key when that key is present, whatever its
  # value, and from its string key otherwise.
  def pick(map, field) do
    case Map.fetch(map, field) do
      {:ok, value} -> value
      :error -> Map.get(map, Atom.to_string(field))
    end
  end

  def built(map), do: %JsonEcho{count: pick(map, :count), enabled: pick(map, :enabled)}

  def plain({:ok, struct}), do: {:ok, Map.delete(struct, :__struct__)}
  def plain(other), do: other

  test "the JSON adapters agree with the references on the BEAM" do
    map = %{:count => 3, :enabled => false, "enabled" => true}
    assert Json.from_map(map, JsonEcho) == {:ok, {built(map), [header: true]}}

    # The same holds for a generated codec, whose encode/2 is proved elsewhere.
    assert Json.from_map(map, OctetRecord) ==
             OctetRecord.encode(%OctetRecord{count: 3, enabled: false}, header: true)

    {:ok, binary} = OctetRecord.encode(%OctetRecord{count: 3, enabled: false})
    assert Json.to_map(binary, schema: OctetRecord) == plain(OctetRecord.decode(binary))
  end

  laws "json adapters", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("json_lean")
    cutoff_impls(Enumerable, except: [List, Map])
    # The adapters call the schema module by name.
    dynamic(&JsonEcho.__fields__/0)
    dynamic(&JsonEcho.__struct__/0)
    dynamic(&JsonEcho.encode/2)
    dynamic(&JsonEcho.decode/1)
    # Header dispatch is a separate path, proved in dispatch_test.exs.
    cutoff &GridCodec.decode/1
    # Error rendering is opaque: the laws compare outcomes, not messages.
    cutoff &Kernel.inspect/1
    cutoff &Kernel.inspect/2
    cutoff &String.Chars.to_string/1
    cutoff &Exception.normalize/3
    cutoff &ArgumentError.exception/1
    cutoff &Exception.message/1
    cutoff &IO.warn/1

    law maps_build_the_struct_their_fields_name(map, header),
      requires: is_map(map),
      expects:
        Json.from_map(map, JsonEcho) === {:ok, {built(map), [header: true]}} and
          Json.from_map(map, JsonEcho, header: header) === {:ok, {built(map), [header: header]}},
      proof: ~LEAN"""
      cases map
      case map pairs =>
        refine ⟨3, fun depth bound => ?_⟩
        obtain ⟨k, rfl⟩ : ∃ k, depth = k + 3 := ⟨depth - 3, by omega⟩
        obtain ⟨count, readCount⟩ := GridCodecProofs.Json.pick_ok pairs "count"
        obtain ⟨enabled, readEnabled⟩ := GridCodecProofs.Json.pick_ok pairs "enabled"
        have byDefault : Elixir.Keyword.«get/3» Lynx.Term.nil (.atom "header") (.atom "true") =
            .ok (.atom "true") := by rfl
        have given : Elixir.Keyword.«get/3» (Lynx.Term.list [.tuple #[.atom "header", header]])
            (.atom "header") (.atom "true") = .ok header := by rfl
        simp only [Lynx.apply, «maps_build_the_struct_their_fields_name:ensures/2»,
          Elixir.GridCodec.Json.«from_map/2»,
          GridCodecProofs.Json.fromMap k pairs _ _ count enabled byDefault readCount readEnabled,
          GridCodecProofs.Json.fromMap k pairs _ _ count enabled given readCount readEnabled,
          «built/1», readCount, readEnabled, Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
        simp only [GridCodecProofs.Json.tuples]
        rfl
      all_goals simp [«maps_build_the_struct_their_fields_name:requires/2», Erlang.erlang.«is_map/1»,
        Lynx.Term.true] at requires
      """

    law to_map_is_decode_without_the_struct_tag(binary),
      requires: is_binary(binary),
      expects: Json.to_map(binary, schema: JsonEcho) === plain(JsonEcho.decode(binary)),
      proof: ~LEAN"""
      cases binary
      case bitstring bytes last valid =>
        have aligned : last = 0 := by
          by_cases h : last = 0
          · exact h
          · simp [«to_map_is_decode_without_the_struct_tag:requires/1», Erlang.erlang.«is_binary/1», h,
              Lynx.Term.true] at requires
        subst last
        refine ⟨0, fun depth _ => ?_⟩
        simp only [Lynx.apply, «to_map_is_decode_without_the_struct_tag:ensures/1»,
          Elixir.GridCodec.Json.«to_map/2»]
        have schema : Elixir.Keyword.«get/2»
            (Lynx.Term.list [.tuple #[.atom "schema", .atom "Elixir.GridCodec.Lynx.JsonEcho"]]) (.atom "schema") =
              .ok (.atom "Elixir.GridCodec.Lynx.JsonEcho") := by rfl
        have resolve : (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth).resolve (.atom "Elixir.GridCodec.Lynx.JsonEcho") (.atom "decode") 1 =
            some (.function true "Elixir.GridCodec.Lynx.JsonEcho" "decode" 1 #[]) := by
          cases depth <;> rfl
        have called (input : Lynx.Term) :
            Erlang.erlang.«apply/3» (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth) (.atom "Elixir.GridCodec.Lynx.JsonEcho") (.atom "decode") (Lynx.Term.list [input]) =
              Elixir.GridCodec.Lynx.JsonEcho.«decode/1» input := by
          unfold Erlang.erlang.«apply/3»
          simp only [Lynx.Term.properList?, Option.map_some, List.length_cons, List.length_nil,
            Nat.reduceAdd]
          rw [resolve]
          change (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth).pure (.function true "Elixir.GridCodec.Lynx.JsonEcho" "decode" 1 #[]) #[input] = _
          rw [Erlang.program.«Elixir.GridCodec.Lynx.JsonEcho:decode/1».pure]
          rfl
        simp only [schema, Lynx.Except.ok_bind]
        simp [called, Elixir.GridCodec.Lynx.JsonEcho.«decode/1», Erlang.erlang.«==/2»]
        split
        · have keys (count : Lynx.Term) : Lynx.Term.getMapKeys [.atom "__struct__"]
              (.map [(.atom "enabled", .atom "true"), (.atom "count", count),
                (.atom "__struct__", .atom "Elixir.GridCodec.Lynx.JsonEcho")]) =
                [.atom "Elixir.GridCodec.Lynx.JsonEcho"] := rfl
          simp [«plain/1», Elixir.Map.«from_struct/1», keys, Erlang.erlang.«is_atom/1»,
            Erlang.maps.«remove/2»]
        · simp [«plain/1»]
        · rename_i notFalse notTrue
          exfalso
          revert notFalse notTrue
          split <;> simp
      all_goals simp [«to_map_is_decode_without_the_struct_tag:requires/1», Erlang.erlang.«is_binary/1»,
        Lynx.Term.true] at requires
      """
  end
end
