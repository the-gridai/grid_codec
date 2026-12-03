defmodule GridCodec.Lynx.CompareTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.OctetRecord
  require OctetRecord

  # Independent reference: the count is the first payload octet, 0xFF is
  # null, and null sorts before every other value.
  defp count_value(255), do: nil
  defp count_value(byte), do: byte

  def count(<<byte, _::binary>>), do: count_value(byte)

  def order(nil, nil), do: :eq
  def order(nil, _), do: :lt
  def order(_, nil), do: :gt
  def order(left, right) when left == right, do: :eq
  def order(left, right) when left < right, do: :lt
  def order(_, _), do: :gt

  def holds(:==, order), do: order == :eq
  def holds(:!=, order), do: order != :eq
  def holds(:<, order), do: order == :lt
  def holds(:<=, order), do: order != :gt
  def holds(:>, order), do: order == :gt
  def holds(:>=, order), do: order != :lt

  def against_value(wire, op, value),
    do: OctetRecord.compare(wire, :count, op, value, header: false)

  def against_binary(left, op, right),
    do: OctetRecord.compare(left, :count, op, right, header: false, rhs: :binary)

  test "generated comparison orders null first on the BEAM" do
    assert against_value(<<255, 0>>, :<, 0)
    assert against_value(<<3, 0>>, :>, nil)
    assert against_value(<<255, 0>>, :==, nil)
    assert against_binary(<<2, 0>>, :<=, <<9, 1>>)
  end

  laws "generated comparison", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("compare_lean")
    # Listing U8 lets function_exported?/3 answer that it has no custom comparator.
    dynamic(&GridCodec.Types.U8.get_value/3)
    cutoff &Kernel.inspect/1
    cutoff &ArgumentError.exception/1

    law value_comparison_orders_null_first(wire, value),
      requires: is_binary(wire) and byte_size(wire) >= 1 and (is_nil(value) or is_integer(value)),
      expects:
        (
          order = order(count(wire), value)

          against_value(wire, :==, value) === holds(:==, order) and
            against_value(wire, :!=, value) === holds(:!=, order) and
            against_value(wire, :<, value) === holds(:<, order) and
            against_value(wire, :<=, value) === holds(:<=, order) and
            against_value(wire, :>, value) === holds(:>, order) and
            against_value(wire, :>=, value) === holds(:>=, order)
        ),
      proof: ~LEAN"""
      cases wire <;>
        simp [«value_comparison_orders_null_first:requires/2», Erlang.erlang.«is_binary/1»]
          at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨bytes⟩⟩
      simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size] at requires
      have long : 1 ≤ bytes.length := by
        have short : ¬ (bytes.length : Int) < 1 := fun less => requires.1 (Int.compare_eq_lt.mpr less)
        omega
      have domain : value = .atom "nil" ∨ ∃ x : Int, value = .integer x := by
        cases value <;> simp [Erlang.erlang.«==/2», Erlang.erlang.«is_integer/1»] at requires ⊢
        all_goals exact requires.2
      match bytes, long with
      | a :: rest, _ =>
        refine ⟨0, fun depth _ => ?_⟩
        change «value_comparison_orders_null_first:ensures/2»
          (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth)
          (GridCodecProofs.wireBytes (a :: rest)) value = _
        exact GridCodecProofs.Compare.value _ (by cases depth <;> rfl) a rest value domain
      """

    law binary_comparison_reads_both_fields(left, right),
      requires:
        is_binary(left) and byte_size(left) >= 1 and is_binary(right) and byte_size(right) >= 1,
      expects:
        (
          order = order(count(left), count(right))

          against_binary(left, :==, right) === holds(:==, order) and
            against_binary(left, :!=, right) === holds(:!=, order) and
            against_binary(left, :<, right) === holds(:<, order) and
            against_binary(left, :<=, right) === holds(:<=, order) and
            against_binary(left, :>, right) === holds(:>, order) and
            against_binary(left, :>=, right) === holds(:>=, order)
        ),
      proof: ~LEAN"""
      cases left <;> cases right <;>
        simp [«binary_comparison_reads_both_fields:requires/2», Erlang.erlang.«is_binary/1»]
          at requires
      rename_i first firstLast firstValid second secondLast secondValid
      by_cases firstAligned : firstLast = 0
      case neg => simp [firstAligned] at requires
      by_cases secondAligned : secondLast = 0
      case neg => simp [secondAligned] at requires
      subst firstLast secondLast
      rcases first with ⟨⟨firstBytes⟩⟩
      rcases second with ⟨⟨secondBytes⟩⟩
      simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size] at requires
      match firstBytes, secondBytes, requires with
      | a :: rest, b :: more, _ =>
        refine ⟨0, fun depth _ => ?_⟩
        change «binary_comparison_reads_both_fields:ensures/2»
          (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth)
          (GridCodecProofs.wireBytes (a :: rest)) (GridCodecProofs.wireBytes (b :: more)) = _
        exact GridCodecProofs.Compare.binary _ (by cases depth <;> rfl) a rest b more
      | [], _, short => exact absurd (by decide) short.1
      | _, [], short => exact absurd (by decide) short.2
      """
  end
end
