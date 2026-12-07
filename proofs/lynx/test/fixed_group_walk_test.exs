defmodule GridCodec.Lynx.FixedGroupWalkTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Group

  defp observe(bytes), do: {:ok, %{payload: bytes}}

  defp decode(bytes, width, count, offset) do
    Group.to_list(%Group{
      binary: bytes,
      block_length: width,
      num_in_group: count,
      entries_offset: offset,
      entry_decoder: &observe/1
    })
  end

  defp reference(_bytes, _width, 0, _offset), do: []

  defp reference(bytes, width, count, offset) do
    entry = binary_part(bytes, offset, width)
    [%{payload: entry} | reference(bytes, width, count - 1, offset + width)]
  end

  defp decode_versioned(bytes, width, count, offset, null_block, batch_decoder) do
    Group.to_list(%Group{
      binary: bytes,
      block_length: width,
      num_in_group: count,
      entries_offset: offset,
      entry_decoder: &observe/1,
      batch_decoder: batch_decoder,
      current_block_length: byte_size(null_block),
      null_block: null_block
    })
  end

  defp reference_versioned(_bytes, _width, 0, _offset, _null_block), do: []

  defp reference_versioned(bytes, width, count, offset, null_block) do
    entry = binary_part(bytes, offset, width)
    fitted = reference_fit(entry, width, null_block)

    [
      %{payload: fitted}
      | reference_versioned(bytes, width, count - 1, offset + width, null_block)
    ]
  end

  defp reference_fit(entry, width, null_block) do
    reader_width = byte_size(null_block)

    if width < reader_width do
      <<_::binary-size(^width), suffix::binary>> = null_block
      entry <> suffix
    else
      <<prefix::binary-size(^reader_width), _::binary>> = entry
      prefix
    end
  end

  laws "sequential fixed group walking", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("group_walk_lean")

    termination_suffix &Group.decode_all_sequential/4, ~LEAN"partial_fixpoint"
    termination_suffix &Group.decode_all_versioned/6, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.reference/4, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.reference_versioned/5, ~LEAN"partial_fixpoint"

    law fixed_group_eager_reads_entries_in_wire_order(bytes, width, count, offset),
      requires:
        is_binary(bytes) and is_integer(width) and is_integer(count) and is_integer(offset) and
          width >= 0 and count >= 0 and offset >= 0 and
          (width > 0 or count == 0) and offset + width * count <= byte_size(bytes),
      ensures: decode(bytes, width, count, offset) === reference(bytes, width, count, offset),
      proof: ~LEAN"""
      cases bytes <;>
        simp [«fixed_group_eager_reads_entries_in_wire_order:requires/4», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      have aligned : last = 0 := by
        by_cases aligned : last = 0
        · exact aligned
        · simp [aligned] at requires
      subst last
      cases width <;> simp [Erlang.erlang.«is_integer/1»] at requires
      rename_i w
      cases count <;> simp at requires
      rename_i n
      cases offset <;> simp at requires
      rename_i o
      rcases storage with ⟨⟨wire⟩⟩
      have domain : 0 ≤ w ∧ 0 ≤ n ∧ 0 ≤ o ∧ (0 < w ∨ w ≤ 0 ∧ n = 0) ∧
          o + w * n ≤ (wire.length : Int) := by
        simpa [Erlang.erlang.«byte_size/1», ByteArray.size, Lynx.Term.true, Lynx.Term.false,
          Lynx.Except.orElse, and_assoc] using requires
      obtain ⟨w, rfl⟩ := Int.eq_ofNat_of_zero_le domain.1
      obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le domain.2.1
      obtain ⟨o, rfl⟩ := Int.eq_ofNat_of_zero_le domain.2.2.1
      have validWidth : 0 < w ∨ n = 0 := by omega
      have fits : o + n * w ≤ wire.length := by
        have fits := domain.2.2.2.2
        rw [Int.mul_comm, ← Int.natCast_mul, ← Int.natCast_add] at fits
        exact Int.ofNat_le.mp fits
      refine ⟨0, fun depth _ => ?_⟩
      change Lynx.apply «fixed_group_eager_reads_entries_in_wire_order:ensures/4»
        Erlang.program.fun_table depth (GridCodecProofs.wireBytes wire)
          (.integer w) (.integer n) (.integer o) = _
      simpa only [Lynx.apply_eq, «fixed_group_eager_reads_entries_in_wire_order:ensures/4»] using
        GridCodecProofs.FixedGroupWalk.eager_order depth wire w n o validWidth fits
      """

    law versioned_fixed_group_eager_fits_each_entry_in_wire_order(
          bytes,
          width,
          count,
          offset,
          null_block,
          batch_decoder
        ),
        requires:
          is_binary(null_block) and is_binary(bytes) and is_integer(width) and
            is_integer(count) and is_integer(offset) and
            width >= 0 and count >= 0 and offset >= 0 and
            (width > 0 or count == 0) and offset + width * count <= byte_size(bytes) and
            (batch_decoder === nil or width != byte_size(null_block)),
        ensures:
          decode_versioned(bytes, width, count, offset, null_block, batch_decoder) ===
            reference_versioned(bytes, width, count, offset, null_block),
        proof: ~LEAN"""
        cases null_block <;>
          simp [«versioned_fixed_group_eager_fits_each_entry_in_wire_order:requires/6»,
            Erlang.erlang.«is_binary/1»] at requires
        rename_i nullStorage nullLast nullValid
        have nullAligned : nullLast = 0 := by
          by_cases aligned : nullLast = 0
          · exact aligned
          · simp [aligned] at requires
        subst nullLast
        cases bytes <;> simp at requires
        rename_i storage last valid
        have aligned : last = 0 := by
          by_cases aligned : last = 0
          · exact aligned
          · simp [aligned] at requires
        subst last
        cases width <;> simp [Erlang.erlang.«is_integer/1»] at requires
        rename_i w
        cases count <;> simp at requires
        rename_i n
        cases offset <;> simp at requires
        rename_i o
        rcases storage with ⟨⟨wire⟩⟩
        rcases nullStorage with ⟨⟨null⟩⟩
        have domain : 0 ≤ w ∧ 0 ≤ n ∧ 0 ≤ o ∧ (0 < w ∨ w ≤ 0 ∧ n = 0) ∧
            o + w * n ≤ (wire.length : Int) ∧
            (batch_decoder = .atom "nil" ∨ w ≠ (null.length : Int)) := by
          by_cases absent : batch_decoder = .atom "nil" <;>
            simpa [Erlang.erlang.«byte_size/1», ByteArray.size, Lynx.Term.true, Lynx.Term.false,
              Erlang.erlang.«=:=/2», Lynx.Term.equalExact_eq_decide, absent,
              Lynx.Except.orElse, and_assoc] using requires
        obtain ⟨w, rfl⟩ := Int.eq_ofNat_of_zero_le domain.1
        obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le domain.2.1
        obtain ⟨o, rfl⟩ := Int.eq_ofNat_of_zero_le domain.2.2.1
        have validWidth : 0 < w ∨ n = 0 := by omega
        have fits : o + n * w ≤ wire.length := by
          have fits := domain.2.2.2.2.1
          rw [Int.mul_comm, ← Int.natCast_mul, ← Int.natCast_add] at fits
          exact Int.ofNat_le.mp fits
        refine ⟨0, fun depth _ => ?_⟩
        have allowed : batch_decoder = .atom "nil" ∨ null.length ≠ w := by
          rcases domain.2.2.2.2.2 with absent | different
          · exact Or.inl absent
          · exact Or.inr (by omega)
        change Lynx.apply «versioned_fixed_group_eager_fits_each_entry_in_wire_order:ensures/6»
          Erlang.program.fun_table depth (GridCodecProofs.wireBytes wire)
            (.integer w) (.integer n) (.integer o) (GridCodecProofs.wireBytes null) batch_decoder = _
        simpa only [Lynx.apply_eq, «versioned_fixed_group_eager_fits_each_entry_in_wire_order:ensures/6»]
          using GridCodecProofs.FixedGroupWalk.eager_versioned_order depth wire null w n o batch_decoder
            validWidth fits allowed
        """
  end
end
