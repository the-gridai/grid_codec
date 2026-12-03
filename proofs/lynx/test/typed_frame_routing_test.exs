defmodule GridCodec.Lynx.TypedFrameRoutingTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Batch.TypedFrames

  defmodule First do
    use Lynx.Recorder

    def decode(payload, header: false), do: {:ok, %{first: payload}}
  end

  defmodule Second do
    use Lynx.Recorder

    def decode(payload, header: false), do: {:ok, %{second: payload}}
  end

  @frames <<21::little-32, 2::little-32, 0::little-32, 3, 1::little-16, 9, 0x5432AB10::little-32,
            17, 2::little-16, 198, 77>>
  @tags %{3 => {3, First, 1}, 17 => {17, Second, 2}}

  defp selected_frame(suffix) do
    TypedFrames.get(
      %TypedFrames{
        num_entries: 2,
        binary: @frames <> suffix,
        frame_offsets: {8, 16},
        tag_to_spec: @tags
      },
      1
    )
  end

  laws "typed frame routing", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("typed_frame_access_lean")

    dynamic(&First.decode/2)
    dynamic(&Second.decode/2)

    law typed_frames_select_the_indexed_tag_and_payload(suffix),
      requires: is_binary(suffix),
      expects: selected_frame(suffix) === {:ok, {0x5432AB10, 17, %{second: <<198, 77>>}}},
      proof: ~LEAN"""
      open _root_.Lynx _root_.Lynx.Term.Bitstring GridCodecProofs in
      exact (by
        cases suffix <;>
          simp [«typed_frames_select_the_indexed_tag_and_payload:requires/1», Erlang.erlang.«is_binary/1»]
            at requires
        rename_i bytes last valid
        by_cases aligned : last = 0
        · subst last
          rcases bytes with ⟨⟨tail⟩⟩
          refine ⟨0, fun depth _ => ?_⟩
          let dispatch := Lynx.Dispatcher.ofTable Erlang.program.fun_table depth
          let first := "Elixir.GridCodec.Lynx.TypedFrameRoutingTest.First"
          let second := "Elixir.GridCodec.Lynx.TypedFrameRoutingTest.Second"
          let leading : List UInt8 := [21, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 3, 1, 0, 9]
          let payload : List UInt8 := [198, 77]
          let packet := wireBytes (leading ++ (16 :: 171 :: 50 :: 84 :: 17 :: 2 :: 0 :: (payload ++ tail)))
          let positions : Array Term := #[.integer 8, .integer 16]
          let tags : Term := .map [(.integer 17, .tuple #[.integer 17, .atom second, .integer 2]),
            (.integer 3, .tuple #[.integer 3, .atom first, .integer 1])]
          let batch : Term := .map [(.atom "tag_to_spec", tags), (.atom "frame_offsets", .tuple positions),
            (.atom "binary", packet), (.atom "num_entries", .integer 2), (.atom "type_specs", .atom "nil"),
            (.atom "__struct__", .atom "Elixir.GridCodec.Batch.TypedFrames")]
          let result : Term := .map [(.atom "second", wireBytes payload)]
          let options : Term := Term.list [.tuple #[.atom "header", .atom "false"]]
          have resolve : dispatch.resolve (.atom second) (.atom "decode") 2 =
              some (.function true second "decode" 2 #[]) := by
            cases depth <;> rfl
          have called :
              Erlang.erlang.«apply/3» dispatch (.atom second) (.atom "decode")
                (Term.list [wireBytes payload, options]) = (.ok (.tuple #[.atom "ok", result]) :
                  Except Exception Term) := by
            unfold Erlang.erlang.«apply/3»
            simp only [Term.properList?, Option.map_some, List.length_cons, List.length_nil, Nat.reduceAdd]
            rw [resolve]
            change (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth).pure
              (.function true "Elixir.GridCodec.Lynx.TypedFrameRoutingTest.Second" "decode" 2 #[])
              #[wireBytes payload, options] = _
            rw [Erlang.program.«Elixir.GridCodec.Lynx.TypedFrameRoutingTest.Second:decode/2».pure]
            rfl
          have read : Elixir.GridCodec.Batch.TypedFrames.«get/2» dispatch batch (.integer 1) =
              .ok (.tuple #[.atom "ok", .tuple #[.integer 0x5432AB10, .integer 17, result]]) := by
            have route :=
              TypedFrameAccess.get_calls_frame_decoder dispatch batch tags (.integer 2) second
                2 1 positions leading payload tail 16 171 50 84 17 2 0 (by decide)
                rfl rfl rfl rfl rfl rfl rfl rfl
            change Elixir.GridCodec.Batch.TypedFrames.«get/2» dispatch batch (.integer 1) = _ at route
            rw [route, called, Lynx.Except.ok_bind]
            rfl
          have frameHeader :
              integerSegment (.integer 0x1500000002000000000000000301000910AB3254110200C64D)
                (.integer 200) 1 false =
              .ok (wireBytes (leading ++ [16, 171, 50, 84, 17, 2, 0] ++ payload)) := rfl
          have tailSegment : binarySegment (wireBytes tail) (.atom "all") 8 =
              .ok (wireBytes tail) := binarySegment_aligned _
          have prepare : «selected_frame/1» dispatch (wireBytes tail) =
              Elixir.GridCodec.Batch.TypedFrames.«get/2» dispatch batch (.integer 1) := by
            unfold «selected_frame/1»
            rw [frameHeader, tailSegment]
            simp only [_root_.Except.bind, Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
            rfl
          change «typed_frames_select_the_indexed_tag_and_payload:ensures/1» dispatch (wireBytes tail) = _
          rw [«typed_frames_select_the_indexed_tag_and_payload:ensures/1», prepare, read, Lynx.Except.ok_bind]
          exact Erlang.erlang.«=:=/2_self» _
        · simp [aligned] at requires)
      """
  end
end
