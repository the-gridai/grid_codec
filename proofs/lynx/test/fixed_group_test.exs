defmodule GridCodec.Lynx.FixedGroupTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Group

  defp observe_entry(bytes), do: {:ok, %{payload: bytes}}

  defp group(bytes, width, count, offset) do
    %Group{
      binary: bytes,
      block_length: width,
      num_in_group: count,
      entries_offset: offset,
      entry_decoder: &observe_entry/1
    }
  end

  defp reference_entry(bytes, width, count, offset, index) do
    if index < 0 or index >= count do
      {:error, {:index_out_of_bounds, index, count}}
    else
      start = offset + width * index
      <<_::binary-size(^start), payload::binary-size(^width), _::binary>> = bytes
      {:ok, %{payload: payload}}
    end
  end

  defp versioned_group(bytes, width, count, offset, null_block) do
    %Group{
      binary: bytes,
      block_length: width,
      num_in_group: count,
      entries_offset: offset,
      entry_decoder: &observe_entry/1,
      current_block_length: byte_size(null_block),
      null_block: null_block
    }
  end

  defp reference_versioned_entry(bytes, width, count, offset, null_block, index) do
    case reference_entry(bytes, width, count, offset, index) do
      {:ok, %{payload: payload}} ->
        reader_width = byte_size(null_block)

        if width < reader_width do
          <<_::binary-size(^width), padding::binary>> = null_block
          {:ok, %{payload: payload <> padding}}
        else
          <<prefix::binary-size(^reader_width), _::binary>> = payload
          {:ok, %{payload: prefix}}
        end

      error ->
        error
    end
  end

  defp entry_in_malformed_group(bytes, width, count, offset, reader_width, null_block, index) do
    group = %Group{
      binary: bytes,
      block_length: width,
      num_in_group: count,
      entries_offset: offset,
      entry_decoder: &observe_entry/1,
      current_block_length: reader_width,
      null_block: null_block
    }

    Group.get_entry(group, index)
  end

  defp malformed_entry_reference(bytes, width, count, offset, index) do
    cond do
      index < 0 or index >= count ->
        {:error, {:index_out_of_bounds, index, count}}

      width == 0 ->
        {:error, {:invalid_block_length, width, count}}

      true ->
        {:error, {:entry_out_of_bounds, index, offset + width * index, width, byte_size(bytes)}}
    end
  end

  laws "fixed group indexing", options: [maxRecDepth: 8192] do
    prelude "lean"

    law fixed_group_index_selects_the_exact_writer_stride(bytes, width, count, offset, index),
      requires:
        is_binary(bytes) and is_integer(width) and is_integer(count) and is_integer(offset) and
          is_integer(index) and width >= 0 and count >= 0 and offset >= 0 and
          (width > 0 or count == 0) and offset + width * count <= byte_size(bytes),
      ensures:
        Group.get_entry(group(bytes, width, count, offset), index) ===
          reference_entry(bytes, width, count, offset, index),
      proof: ~LEAN"""
      cases bytes <;>
        simp [«fixed_group_index_selects_the_exact_writer_stride:requires/5», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      have aligned : last = 0 := by
        by_cases h : last = 0
        · exact h
        · simp [h] at requires
      subst last
      cases width <;> simp [Erlang.erlang.«is_integer/1»] at requires
      rename_i w
      cases count <;> simp at requires
      rename_i n
      cases offset <;> simp at requires
      rename_i o
      cases index <;> simp at requires
      rename_i i
      rcases storage with ⟨⟨wire⟩⟩
      have domain : 0 ≤ w ∧ 0 ≤ n ∧ 0 ≤ o ∧ (0 < w ∨ w ≤ 0 ∧ n = 0) ∧
          o + w * n ≤ (wire.length : Int) := by
        simpa [Erlang.erlang.«byte_size/1», ByteArray.size, Lynx.Term.true, Lynx.Term.false,
          Lynx.Except.orElse, and_assoc] using requires
      refine ⟨0, fun depth _ => ?_⟩
      change Lynx.apply «fixed_group_index_selects_the_exact_writer_stride:ensures/5»
        Erlang.program.fun_table depth (GridCodecProofs.wireBytes wire)
          (.integer w) (.integer n) (.integer o) (.integer i) = _
      simp only [Lynx.apply_eq, «fixed_group_index_selects_the_exact_writer_stride:ensures/5»,
        «group/4», «reference_entry/5», Elixir.GridCodec.Group.«get_entry/2», Bind.bind, Except.bind,
        Pure.pure, Except.pure, Lynx.Term.getMapKeys]
      by_cases negative : i < 0
      · simp [negative, Lynx.Except.orElse, Lynx.Term.true,
          Erlang.erlang.«=:=/2»]
      by_cases beyond : n ≤ i
      · simp [negative, beyond, Lynx.Except.orElse, Lynx.Term.true, Lynx.Term.false,
          Erlang.erlang.«=:=/2»]
      have widthPositive : 0 < w := by omega
      have ordered : i * w = w * i := Int.mul_comm i w
      have entryFits := GridCodecProofs.indexedEntry_fits domain.1 (Int.lt_of_not_ge beyond) domain.2.2.2.2
      have enoughBytes : ¬ ((wire.length : Int) < o + w * i + w) := Int.not_lt.mpr entryFits
      have startNonnegative := Int.add_nonneg domain.2.2.1 (Int.mul_nonneg domain.1 (by omega : 0 ≤ i))
      have ⟨first, second, slice⟩ := wire_slice wire, (o + w * i), w
      simp [negative, beyond, show w ≠ 0 by omega, enoughBytes, ordered,
        Lynx.Except.orElse, Lynx.Term.true, Lynx.Term.false,
        GridCodecProofs.byteSize_wireBytes, slice, first, second, GridCodecProofs.matchTail_wireBytes,
        Elixir.GridCodec.Group.«fit_entry/4», Erlang.erlang.«is_integer/1»,
        «observe_entry/1», Lynx.Term.Bitstring.extract_some, Erlang.erlang.«=:=/2»]
      """
  end

  laws "version-aware fixed group indexing", options: [maxRecDepth: 8192] do
    prelude "lean"

    law versioned_fixed_group_index_fits_the_reader_width(
          bytes,
          width,
          count,
          offset,
          null_block,
          index
        ),
        requires:
          is_binary(bytes) and is_binary(null_block) and is_integer(width) and is_integer(count) and
            is_integer(offset) and is_integer(index) and width >= 0 and count >= 0 and offset >= 0 and
            (width > 0 or count == 0) and offset + width * count <= byte_size(bytes),
        ensures:
          Group.get_entry(versioned_group(bytes, width, count, offset, null_block), index) ===
            reference_versioned_entry(bytes, width, count, offset, null_block, index),
        proof: ~LEAN"""
        cases bytes <;>
          simp [«versioned_fixed_group_index_fits_the_reader_width:requires/6», Erlang.erlang.«is_binary/1»] at requires
        rename_i storage last valid
        by_cases aligned : last = 0
        · subst last
          cases null_block <;> simp at requires
          rename_i nullStorage last validNull
          by_cases alignedNull : last = 0
          · subst last
            cases width <;> simp [Erlang.erlang.«is_integer/1»] at requires
            rename_i w
            cases count <;> simp at requires
            rename_i n
            cases offset <;> simp at requires
            rename_i o
            cases index <;> simp at requires
            rename_i i
            rcases storage with ⟨⟨wire⟩⟩
            rcases nullStorage with ⟨⟨null⟩⟩
            have domain : 0 ≤ w ∧ 0 ≤ n ∧ 0 ≤ o ∧ (0 < w ∨ w ≤ 0 ∧ n = 0) ∧
                o + w * n ≤ (wire.length : Int) := by
              simpa [Erlang.erlang.«byte_size/1», ByteArray.size, Lynx.Term.true, Lynx.Term.false,
                Lynx.Except.orElse, and_assoc] using requires
            refine ⟨0, fun depth _ => ?_⟩
            change Lynx.apply «versioned_fixed_group_index_fits_the_reader_width:ensures/6»
              Erlang.program.fun_table depth (GridCodecProofs.wireBytes wire) (.integer w)
                (.integer n) (.integer o) (GridCodecProofs.wireBytes null) (.integer i) = _
            simp only [Lynx.apply_eq, «versioned_fixed_group_index_fits_the_reader_width:ensures/6»,
              «versioned_group/5», «reference_versioned_entry/6», «reference_entry/5»,
              Elixir.GridCodec.Group.«get_entry/2», GridCodecProofs.byteSize_wireBytes,
              Bind.bind, Except.bind, Pure.pure, Except.pure, Lynx.Term.getMapKeys]
            by_cases negative : i < 0
            · simp [negative, Lynx.Except.orElse, Lynx.Term.true, Erlang.erlang.«=:=/2»]
            by_cases beyond : n ≤ i
            · simp [negative, beyond, Lynx.Except.orElse, Lynx.Term.true, Lynx.Term.false,
                Erlang.erlang.«=:=/2»]
            have widthPositive : 0 < w := by omega
            have ordered : i * w = w * i := Int.mul_comm i w
            have entryFits := GridCodecProofs.indexedEntry_fits domain.1 (Int.lt_of_not_ge beyond) domain.2.2.2.2
            have enoughBytes : ¬ ((wire.length : Int) < o + w * i + w) := Int.not_lt.mpr entryFits
            let start := (o + w * i).toNat
            let size := w.toNat
            let entry := (wire.drop start).take size
            have startNonnegative := Int.add_nonneg domain.2.2.1 (Int.mul_nonneg domain.1 (by omega : 0 ≤ i))
            have sizeValue : (size : Int) = w := Int.toNat_of_nonneg domain.1
            have afterStart : size ≤ (wire.drop start).length := by simp only [List.length_drop]; omega
            have entryLength : entry.length = size := by
              simpa only [entry, List.length_take] using Nat.min_eq_left afterStart
            have ⟨first, second, slice⟩ := wire_slice wire, (o + w * i), w
            simp [negative, beyond, show w ≠ 0 by omega, enoughBytes, ordered,
              Lynx.Except.orElse, Lynx.Term.true, Lynx.Term.false,
              GridCodecProofs.byteSize_wireBytes, slice, first, second, GridCodecProofs.matchTail_wireBytes,
              «observe_entry/1», Lynx.Term.Bitstring.extract_some, Bind.bind]
            by_cases pad : w < (null.length : Int)
            · let paddingSize := null.length - size
              have paddingSizeValue : (paddingSize : Int) = (null.length : Int) - w := by
                dsimp [paddingSize]
                rw [Int.ofNat_sub (by omega), sizeValue]
              have coversTail : size + paddingSize = null.length := by dsimp [paddingSize]; omega
              have padding := GridCodecProofs.binaryPart_wireBytes null size paddingSize (by omega)
              rw [sizeValue, paddingSizeValue] at padding
              have tailLength : (null.drop size).length = paddingSize := List.length_drop
              rw [← tailLength, List.take_length] at padding
              have matchPadding := GridCodecProofs.matchBinary_wireBytes null size (by omega)
              rw [sizeValue] at matchPadding
              have segment (bytes : List UInt8) :
                  Lynx.Term.Bitstring.binarySegment (GridCodecProofs.wireBytes bytes)
                      (.atom "all") 8 = .ok (GridCodecProofs.wireBytes bytes) :=
                Lynx.Term.Bitstring.binarySegment_aligned _
              have append (left right : List UInt8) :
                  Lynx.Term.Bitstring.append (GridCodecProofs.wireBytes left)
                      (GridCodecProofs.wireBytes right) = .ok (GridCodecProofs.wireBytes (left ++ right)) :=
                Lynx.Term.Bitstring.append_bytes left right
              simp [Elixir.GridCodec.Group.«fit_entry/4», Elixir.GridCodec.Group.«pad_entry/4»,
                Erlang.erlang.«is_integer/1», pad, Int.not_le.mpr pad, padding, matchPadding,
                GridCodecProofs.matchTail_wireBytes, Lynx.Term.Bitstring.extract_some,
                segment, append, Except.bind, Erlang.erlang.«=:=/2»]
            · have readerFits : null.length ≤ entry.length := by rw [entryLength]; omega
              have matchPrefix := GridCodecProofs.matchBinary_wireBytes entry null.length readerFits
              by_cases trim : (null.length : Int) < w
              · have readerPrefix := GridCodecProofs.binaryPart_wireBytes entry 0 null.length (by omega)
                simp only [entry, start, size, Int.natCast_zero, List.drop_zero] at readerPrefix
                dsimp only [entry, start, size] at matchPrefix
                simp [Elixir.GridCodec.Group.«fit_entry/4», Erlang.erlang.«is_integer/1»,
                  pad, trim, readerPrefix, matchPrefix, GridCodecProofs.matchTail_wireBytes,
                  Lynx.Term.Bitstring.extract_some, Erlang.erlang.«=:=/2»]
              · have matching : null.length = entry.length := by rw [entryLength]; omega
                rw [matching, List.take_length] at matchPrefix
                rw [← matching] at matchPrefix
                dsimp only [entry, start, size] at matchPrefix
                simp [Elixir.GridCodec.Group.«fit_entry/4», Erlang.erlang.«is_integer/1»,
                  pad, trim, matchPrefix, GridCodecProofs.matchTail_wireBytes,
                  Lynx.Term.Bitstring.extract_some, Erlang.erlang.«=:=/2»]
          · simp [alignedNull] at requires
        · simp [aligned] at requires
        """
  end

  laws "malformed fixed group indexing", options: [maxRecDepth: 8192] do
    prelude "lean"

    law malformed_fixed_group_entries_report_exact_bounds(
          bytes,
          width,
          count,
          offset,
          reader_width,
          null_block,
          index
        ),
        requires:
          is_binary(bytes) and is_integer(width) and is_integer(count) and is_integer(offset) and
            is_integer(index) and width >= 0 and count >= 0 and offset >= 0 and
            (index < 0 or index >= count or width == 0 or
               byte_size(bytes) < offset + width * index + width),
        ensures:
          entry_in_malformed_group(bytes, width, count, offset, reader_width, null_block, index) ===
            malformed_entry_reference(bytes, width, count, offset, index),
        proof: ~LEAN"""
        cases bytes <;>
          simp [«malformed_fixed_group_entries_report_exact_bounds:requires/7», Erlang.erlang.«is_binary/1»] at requires
        rename_i storage last valid
        by_cases aligned : last = 0
        · subst last
          cases width <;> simp [Erlang.erlang.«is_integer/1»] at requires
          rename_i w
          cases count <;> simp at requires
          rename_i n
          cases offset <;> simp at requires
          rename_i o
          cases index <;> simp at requires
          rename_i i
          rcases storage with ⟨⟨wire⟩⟩
          refine ⟨0, fun depth _ => ?_⟩
          change Lynx.apply «malformed_fixed_group_entries_report_exact_bounds:ensures/7»
            Erlang.program.fun_table depth (GridCodecProofs.wireBytes wire)
              (.integer w) (.integer n) (.integer o) reader_width null_block (.integer i) = _
          simp only [Lynx.apply_eq, «malformed_fixed_group_entries_report_exact_bounds:ensures/7»,
            «entry_in_malformed_group/7», «malformed_entry_reference/5»,
            Elixir.GridCodec.Group.«get_entry/2», Bind.bind, Except.bind, Pure.pure, Except.pure,
            Lynx.Term.getMapKeys]
          by_cases negative : i < 0
          · simp [negative, Lynx.Except.orElse, Lynx.Term.true, Erlang.erlang.«=:=/2»]
          by_cases beyond : n ≤ i
          · simp [negative, beyond, Lynx.Except.orElse, Lynx.Term.true, Lynx.Term.false,
              Erlang.erlang.«=:=/2»]
          have positive : 0 < n := by omega
          by_cases zero : w = 0
          · subst w
            simp [negative, beyond, positive, Lynx.Except.orElse, Lynx.Term.true, Lynx.Term.false,
              Erlang.erlang.«==/2», Erlang.erlang.«=:=/2»]
          have outside : (wire.length : Int) < o + w * i + w := by
            simpa [Erlang.erlang.«byte_size/1», ByteArray.size, Lynx.Except.orElse, Lynx.Term.true,
              Lynx.Term.false, negative, beyond, zero, Erlang.erlang.«==/2»] using requires.2
          simp [negative, beyond, zero, outside, Int.mul_comm i w, Lynx.Except.orElse,
            Lynx.Term.true, Lynx.Term.false, GridCodecProofs.byteSize_wireBytes,
            Erlang.erlang.«==/2», Erlang.erlang.«=:=/2»]
        · simp [aligned] at requires
        """
  end

  defp valid_limits?(opts) do
    entries = Keyword.get(opts, :max_entries, 65_535)
    bytes = Keyword.get(opts, :max_bytes, 8_388_608)
    is_integer(entries) and entries >= 0 and is_integer(bytes) and bytes >= 0
  end

  defp parse_shape(input, opts) do
    case Group.parse(input, &observe_entry/1, opts) do
      {:ok,
       %Group{block_length: width, num_in_group: count, entries_offset: offset, binary: wire}} ->
        {:ok, width, count, offset, wire}

      error ->
        error
    end
  end

  defp parse_reference(<<a, b, c, d, _body::binary>> = input, opts) do
    width = a + 256 * b
    count = c + 256 * d
    needed = width * count
    available = byte_size(input) - 4
    max_entries = Keyword.get(opts, :max_entries, 65_535)
    max_bytes = Keyword.get(opts, :max_bytes, 8_388_608)

    case {width, count} do
      {0, count} when count > 0 -> {:error, {:invalid_block_length, 0, count}}
      _ when count > max_entries -> {:error, {:max_entries_exceeded, count, max_entries}}
      _ when needed > max_bytes -> {:error, {:max_bytes_exceeded, needed, max_bytes}}
      _ when needed > available -> {:error, {:insufficient_data, available, needed}}
      _ -> {:ok, width, count, 4, input}
    end
  end

  laws "fixed group parser", options: [maxRecDepth: 8192] do
    prelude "lean"

    law fixed_group_parser_checks_width_count_limits_and_payload(input, opts),
      requires: is_binary(input) and byte_size(input) >= 4 and valid_limits?(opts),
      ensures: parse_shape(input, opts) === parse_reference(input, opts),
      proof: ~LEAN"""
      cases input <;>
        simp [«fixed_group_parser_checks_width_count_limits_and_payload:requires/2», Erlang.erlang.«is_binary/1»] at requires
      rename_i bytes last valid
      have aligned : last = 0 := by
        by_cases h : last = 0
        · exact h
        · simp [h] at requires
      subst last
      have enough : (4 : Int) ≤ bytes.size := by simpa [Erlang.erlang.«byte_size/1»] using requires.1
      have limits := requires.2
      rcases bytes with ⟨⟨contents⟩⟩
      rcases contents with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, body⟩⟩⟩⟩
      all_goals try simp [ByteArray.size] at enough
      let wire := a :: b :: c :: d :: body
      change «fixed_group_parser_checks_width_count_limits_and_payload:ensures/2»
        (GridCodecProofs.wireBytes wire) opts = _
      have readByte (byte : UInt8) (tail : List UInt8) :
          Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
              (.integer 8) 1 false false =
            some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
        Lynx.Term.Bitstring.matchInteger_byte byte tail _
      have notShort : ¬ ((body.length : Int) + 1 + 1 + 1 + 1 < 4) := by omega
      have available : (body.length : Int) + 1 + 1 + 1 + 1 - 4 = (body.length : Int) := by omega
      simp only [«fixed_group_parser_checks_width_count_limits_and_payload:ensures/2»,
        «parse_shape/2», «parse_reference/2», Elixir.GridCodec.Group.«parse/3», Bind.bind, Except.bind,
        Pure.pure, Except.pure, wire, readByte, GridCodecProofs.matchInteger_wireLE16,
        GridCodecProofs.matchTail_wireBytes, Lynx.Term.Bitstring.extract_some]
      simp only [«valid_limits?/1»] at limits
      generalize Elixir.Keyword.«get/3» opts (.atom "max_entries") (.integer 65535) = getMaxEntries at limits ⊢
      generalize Elixir.Keyword.«get/3» opts (.atom "max_bytes") (.integer 8388608) = getMaxBytes at limits ⊢
      cases getMaxEntries <;> cases getMaxBytes <;> simp at limits ⊢
      rename_i maxEntries maxBytes
      cases maxEntries <;> simp [Erlang.erlang.«is_integer/1»] at limits
      rename_i maxEntries
      cases maxBytes <;> simp at limits
      rename_i maxBytes
      let width : Int := (a.toNat : Int) + 256 * (b.toNat : Int)
      let count : Int := (c.toNat : Int) + 256 * (d.toNat : Int)
      have bodyNonnegative : ¬ ((body.length : Int) < 0) := by omega
      have order : count * width = width * count := Int.mul_comm count width
      dsimp only [width, count] at order
      simp [GridCodecProofs.byteSize_wireBytes, notShort, available, order, Lynx.Term.true, Lynx.Term.false]
      by_cases zeroWidth : width = 0 <;> by_cases positiveCount : 0 < count <;>
        by_cases tooMany : maxEntries < count <;> by_cases tooLarge : maxBytes < width * count <;>
        by_cases truncated : (body.length : Int) < width * count
      all_goals
        dsimp only [width, count] at zeroWidth positiveCount tooMany tooLarge truncated
        simp [zeroWidth, positiveCount, tooMany, tooLarge, truncated, Int.not_lt.mpr limits.2,
          bodyNonnegative, Lynx.Term.getMapKeys, Erlang.erlang.«=:=/2»] <;> rfl
      """

    law fixed_group_parser_rejects_every_short_header(input, opts),
      requires: is_binary(input) and byte_size(input) < 4,
      ensures:
        Group.parse(input, &observe_entry/1, opts) ===
          {:error, {:insufficient_header, byte_size(input), 4}},
      proof: ~LEAN"""
      cases input <;>
        simp [«fixed_group_parser_rejects_every_short_header:requires/2», Erlang.erlang.«is_binary/1»] at requires
      rename_i bytes last valid
      have aligned : last = 0 := by
        by_cases h : last = 0
        · exact h
        · simp [h] at requires
      subst last
      have short : (bytes.size : Int) < 4 := by
        simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
      simp [«fixed_group_parser_rejects_every_short_header:ensures/2», Elixir.GridCodec.Group.«parse/3»,
        Erlang.erlang.«byte_size/1», short, Lynx.Term.true, Erlang.erlang.«=:=/2»]
      """
  end
end
