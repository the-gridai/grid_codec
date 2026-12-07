defmodule GridCodec.Lynx.FramingTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Batch.{PaddedUnion, PerTypeGroups, TypedFrames}
  alias GridCodec.Group

  defp complete_fixed_group?(<<width_lo, width_hi, count_lo, count_hi, body::binary>>) do
    width = width_lo + 256 * width_hi
    count = count_lo + 256 * count_hi
    not (width == 0 and count > 0) and byte_size(body) >= width * count
  end

  defp complete_fixed_group?(_), do: false

  defp fixed_group_spec(<<width_lo, width_hi, count_lo, count_hi, body::binary>> = input) do
    width = width_lo + 256 * width_hi
    count = count_lo + 256 * count_hi
    size = width * count

    <<_entries::binary-size(^size), suffix::binary>> = body
    {:ok, width, count, 4 + size, suffix, 4, input, suffix}
  end

  defp fixed_group_shape(%Group{entries_offset: offset, binary: bytes} = group, suffix) do
    {:ok, Group.block_length(group), Group.count(group), Group.total_size(group), suffix, offset,
     bytes, Group.rest(group)}
  end

  defp observe_batch(_bytes, acc), do: acc

  defp fixed_group_parser_shapes(input, reader_width, null_block) do
    {plain, plain_suffix} = Group.parse_with_rest!(input, &decode_entry/1)
    {batch, batch_suffix} = Group.parse_with_rest!(input, &decode_entry/1, &observe_batch/2)

    {%Group{current_block_length: stored_width, null_block: stored_null} = versioned,
     versioned_suffix} =
      Group.parse_with_rest!(input, &decode_entry/1, &observe_batch/2, reader_width, null_block)

    {fixed_group_shape(plain, plain_suffix), fixed_group_shape(batch, batch_suffix),
     fixed_group_shape(versioned, versioned_suffix), stored_width, stored_null}
  end

  defp fixed_group_parser_reference(input, reader_width, null_block) do
    shape = fixed_group_spec(input)
    {shape, shape, shape, reader_width, null_block}
  end

  laws "fixed group boundary for all complete payloads", options: [maxRecDepth: 8192] do
    prelude "lean"
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1

    law fixed_group_preserves_the_exact_suffix(input, reader_width, null_block),
      requires: is_binary(input) and byte_size(input) >= 4 and complete_fixed_group?(input),
      ensures:
        fixed_group_parser_shapes(input, reader_width, null_block) ===
          fixed_group_parser_reference(input, reader_width, null_block),
      proof: ~LEAN"""
      cases input <;>
        simp [«fixed_group_preserves_the_exact_suffix:requires/3», Erlang.erlang.«is_binary/1»] at requires
      rename_i bytes last valid
      by_cases aligned : last = 0
      · subst last
        have enough : (4 : Int) ≤ bytes.size := by
          simpa [Erlang.erlang.«byte_size/1»] using requires.1
        rcases bytes with ⟨⟨contents⟩⟩
        rcases contents with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, rest⟩⟩⟩⟩
        all_goals try simp [ByteArray.size] at enough
        have readByte (byte : UInt8) (tail : List UInt8) :
            Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
                (.integer 8) 1 false false =
              some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
          Lynx.Term.Bitstring.matchInteger_byte byte tail _
        have readWord := GridCodecProofs.matchInteger_wireLE16
        have readTail := GridCodecProofs.matchTail_wireBytes
        have sized (wire : List UInt8) :
            Erlang.erlang.«byte_size/1» (GridCodecProofs.wireBytes wire) =
              .ok (.integer wire.length) := by simp [GridCodecProofs.wireBytes, Erlang.erlang.«byte_size/1», ByteArray.size]
        have inputSize := sized (a :: b :: c :: d :: rest)
        have restSize := sized rest
        dsimp only [GridCodecProofs.wireBytes] at *
        let width : Int := (a.toNat : Int) + 256 * (b.toNat : Int)
        let count : Int := (c.toNat : Int) + 256 * (d.toNat : Int)
        have enoughHeader : ¬ ((rest.length : Int) + 1 + 1 + 1 + 1 < 4) := by omega
        have sizeOrder : count * width = width * count := Int.mul_comm count width
        have validGroup : (width = 0 → ¬ 0 < count) ∧ width * count ≤ (rest.length : Int) := by
          by_cases zeroWidth : width = 0 <;> by_cases positiveCount : 0 < count <;>
            dsimp only [width, count] at zeroWidth positiveCount ⊢
          all_goals
            simp [«complete_fixed_group?/1», readByte, readTail, Lynx.Term.Bitstring.extract_some,
              restSize, Bind.bind, Except.bind, Lynx.Term.true, Lynx.Term.false, zeroWidth,
              positiveCount, Erlang.erlang.«==/2», Int.not_lt] at requires ⊢
          all_goals exact requires.2
        have complete := validGroup.2
        have sizeNonnegative : 0 ≤ width * count := Int.mul_nonneg (by dsimp [width]; omega) (by dsimp [count]; omega)
        let size := (width * count).toNat
        have sizeValue : (size : Int) = width * count := Int.toNat_of_nonneg sizeNonnegative
        have sizeBound : size ≤ rest.length := by omega
        have remaining : ¬ ((rest.length : Int) - width * count < 0) := by omega
        have enoughData : ¬ ((rest.length : Int) < width * count) := Int.not_lt.mpr complete
        have suffixBytes : (⟨rest.toArray⟩ : ByteArray).extract size rest.length =
            ⟨(rest.drop size).toArray⟩ := by
          apply ByteArray.ext
          apply Array.toList_inj.mp
          simp [ByteArray.data_extract, List.extract_eq_take_drop]
          simpa only [List.length_drop] using (List.take_length (l := rest.drop size))
        have slice :
            Erlang.erlang.«binary_part/3» (GridCodecProofs.wireBytes rest)
                (.integer (width * count)) (.integer ((rest.length : Int) - width * count)) =
              .ok (GridCodecProofs.wireBytes (rest.drop size)) := by
          have stop : width * count + ((rest.length : Int) - width * count) = (rest.length : Int) := by omega
          dsimp only [size] at suffixBytes
          simp [Erlang.erlang.«binary_part/3», GridCodecProofs.wireBytes, remaining, sizeNonnegative,
            complete, stop, suffixBytes, size, ByteArray.size]
        have matchBody := GridCodecProofs.matchBinary_byte_prefix (rest.take size) (rest.drop size)
        rw [List.take_append_drop, List.length_take, Nat.min_eq_left sizeBound, sizeValue] at matchBody
        have fullSlice := GridCodecProofs.binaryPart_wireBytes (a :: b :: c :: d :: rest)
          (size + 4) (rest.length - size) (by simp only [List.length_cons]; omega)
        have skipLength : ((size + 4 : Nat) : Int) = 4 + width * count := by
          rw [Int.natCast_add, sizeValue]
          omega
        have suffixLength : ((rest.length - size : Nat) : Int) =
            ((a :: b :: c :: d :: rest).length : Int) - (4 + width * count) := by
          rw [Int.ofNat_sub sizeBound, sizeValue]
          simp only [List.length_cons, Int.natCast_succ]
          omega
        have dropHeader : (a :: b :: c :: d :: rest).drop (size + 4) = rest.drop size := by
          rw [Nat.add_comm size 4, ← List.drop_drop]
          rfl
        have dropLength : (rest.drop size).length = rest.length - size := List.length_drop
        rw [skipLength, suffixLength, dropHeader, ← dropLength, List.take_length] at fullSlice
        have enoughFull : ¬ (((a :: b :: c :: d :: rest).length : Int) < 4 + width * count) := by
          simp only [List.length_cons, Int.natCast_succ]
          omega
        dsimp only [GridCodecProofs.wireBytes, width, count] at slice matchBody enoughData sizeOrder fullSlice enoughFull
        simp only [List.length_cons, Int.natCast_succ] at fullSlice enoughFull
        by_cases zeroWidth : width = 0
        all_goals dsimp only [width, count] at zeroWidth
        · have zeroCount := validGroup.1 zeroWidth
          dsimp only [count] at zeroCount
          simp [zeroWidth] at slice matchBody fullSlice
          have notNegative : ¬ ((rest.length : Int) < 0) := by omega
          simp [«fixed_group_preserves_the_exact_suffix:ensures/3», «fixed_group_parser_shapes/3»,
            «fixed_group_shape/2», «fixed_group_parser_reference/3», «fixed_group_spec/1»,
            Elixir.GridCodec.Group.«parse_with_rest!/2», Elixir.GridCodec.Group.«parse_with_rest!/3»,
            Elixir.GridCodec.Group.«parse_with_rest!/5»,
            Elixir.GridCodec.Group.«parse_with_rest!/6», Elixir.GridCodec.Group.«parse_with_rest!/8»,
            Elixir.GridCodec.Group.«block_length/1», Elixir.GridCodec.Group.«count/1»,
            Elixir.GridCodec.Group.«total_size/1», Elixir.GridCodec.Group.«rest/1»,
            inputSize, restSize, readByte, readWord, readTail, Lynx.Term.Bitstring.extract_some,
            Bind.bind, Pure.pure, Except.pure, enoughHeader, notNegative, zeroWidth, zeroCount,
            slice, matchBody, fullSlice, Lynx.Term.getMapKeys, Erlang.erlang.«=:=/2»]
        · simp [«fixed_group_preserves_the_exact_suffix:ensures/3», «fixed_group_parser_shapes/3»,
          «fixed_group_shape/2», «fixed_group_parser_reference/3», «fixed_group_spec/1»,
          Elixir.GridCodec.Group.«parse_with_rest!/2», Elixir.GridCodec.Group.«parse_with_rest!/3»,
          Elixir.GridCodec.Group.«parse_with_rest!/5»,
          Elixir.GridCodec.Group.«parse_with_rest!/6», Elixir.GridCodec.Group.«parse_with_rest!/8»,
          Elixir.GridCodec.Group.«block_length/1», Elixir.GridCodec.Group.«count/1»,
          Elixir.GridCodec.Group.«total_size/1», Elixir.GridCodec.Group.«rest/1»,
          inputSize, restSize, readByte, readWord, readTail, Lynx.Term.Bitstring.extract_some,
          Bind.bind, Pure.pure, Except.pure, enoughHeader, enoughData, sizeOrder, zeroWidth,
          slice, matchBody, fullSlice, enoughFull, Lynx.Term.getMapKeys, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """
  end

  laws "fixed group framing", options: [maxRecDepth: 8192] do
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1

    law fixed_group_header_and_remainder,
      ensures:
        (case Group.parse(<<2, 0, 2, 0, 10, 11, 20, 21, 7>>, &decode_entry/1) do
           {:ok, group} ->
             Group.count(group) === 2 and Group.block_length(group) === 2 and
               Group.rest(group) === <<7>>

           _ ->
             false
         end)

    law fixed_group_rejects_truncated_entries,
      ensures:
        Group.parse(<<2, 0, 2, 0, 10, 11, 20>>, &decode_entry/1) ===
          {:error, {:insufficient_data, 3, 4}}

    law pads_legacy_entry_with_only_the_missing_suffix,
      ensures:
        Group.pad_entry(<<5, 6>>, 2, 4, <<0, 0, 255, 254>>) === <<5, 6, 255, 254>> and
          Group.pad_entry(<<5, 6, 7>>, 3, 2, <<>>) === <<5, 6, 7>>
  end

  laws "version-aware fixed group entries", options: [maxRecDepth: 8192] do
    prelude "lean"
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1

    law reads_known_prefixes_at_the_writer_stride,
      ensures:
        (case Group.parse_with_rest!(
                <<2, 0, 2, 0, 10, 11, 20, 21, 7>>,
                &decode_byte/1,
                &decode_two_bytes/2,
                1,
                <<0>>
              ) do
           {group, <<7>>} ->
             Group.count(group) === 2 and Group.get_entry(group, 0) === {:ok, %{value: 10}} and
               Group.get_entry(group, 1) === {:ok, %{value: 20}}

           _ ->
             false
         end),
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 4
      intro extra
      rfl
      """
  end

  laws "length-prefixed group framing", options: [maxRecDepth: 8192] do
    prelude "lean"
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1

    law reads_two_variable_length_entries_and_leaves_suffix,
      ensures:
        Group.parse_framed_with_rest!(
          <<2, 0, 0, 0, 1, 0, 0xA5, 2, 0, 0xBE, 0xEF, 7>>,
          &decode_entry/1
        ) === {[%{payload: <<0xA5>>}, %{payload: <<0xBE, 0xEF>>}], <<7>>},
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 4
      intro extra
      cbv
      """
  end

  laws "batch framing", options: [maxRecDepth: 8192] do
    prelude "lean"
    # Empty batches use lists and bypass the range and protocol fallback paths.
    cutoff &Kernel.inspect/1
    cutoff &Macro.classify_atom/1
    cutoff &String.Chars.to_string/1
    cutoff &Enumerable.reduce/3
    cutoff &:lists.seq/3
    cutoff &Enum.reduce_range/5
    cutoff &Enum.map_range/4
    cutoff &Map.do_map/2
    cutoff &Range.size/1

    law empty_batch_headers_produce_zero_count,
      ensures:
        (case {PaddedUnion.decode(<<5, 0, 0, 0>>, []), PerTypeGroups.decode(<<0, 0>>, [])} do
           {{:ok, padded}, {:ok, per_type}} ->
             PaddedUnion.count(padded) === 0 and PerTypeGroups.count(per_type) === 0

           _ ->
             false
         end),
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 4
      intro extra
      cbv <;> simp only [Lynx.Term.mapEntries_nil, GridCodecProofs.enumeration_nil] <;> cbv
      """

    law undersized_batch_headers,
      ensures:
        PaddedUnion.decode(<<>>, []) === {:error, {:insufficient_data, 0, 4}} and
          PerTypeGroups.decode(<<>>, []) === {:error, {:insufficient_data, 0, 2}},
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 4
      intro extra
      rfl
      """
  end

  # TypedFrames.decode/2 uses List.to_tuple/1, pending BIF support in Lynx.
  test "typed frames parse an empty batch on the BEAM" do
    assert {:ok, batch} = TypedFrames.decode(<<4, 0, 0, 0, 0, 0, 0, 0>>, [])
    assert TypedFrames.count(batch) == 0
    assert {:error, {:insufficient_data, 0, 8}} = TypedFrames.decode(<<>>, [])
  end

  defp decode_entry(bytes), do: {:ok, %{payload: bytes}}
  defp decode_byte(<<byte>>), do: {:ok, %{value: byte}}
  defp decode_two_bytes(<<first, second>>, []), do: [%{value: first}, %{value: second}]
end
