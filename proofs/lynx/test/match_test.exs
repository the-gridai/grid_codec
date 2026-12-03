defmodule GridCodec.Lynx.MatchTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.{OctetMatches, OctetRecord}

  # Independent layout: an 8-byte header, then the count and flag octets.
  # 0xFF is the null sentinel for both fields; any other nonzero flag is true.
  defp count_value(255), do: nil
  defp count_value(byte), do: byte
  defp flag_value(0), do: false
  defp flag_value(255), do: nil
  defp flag_value(_), do: true

  def framed(<<_::binary-size(8), count, flag, _::binary>>),
    do: {count_value(count), flag_value(flag)}

  def payload(<<count, _::binary>>), do: count_value(count)
  def payload(_), do: nil

  # A condition that reads a null field does not match.
  def selected({count, flag}) do
    if flag == true and count != nil and Bitwise.band(count, 1) == 1,
      do: {:match, %{count: count, enabled: flag}},
      else: :no_match
  end

  test "match predicates read the declared octets on the BEAM" do
    {:ok, wire} = OctetRecord.encode(%OctetRecord{count: 7, enabled: true})

    assert OctetMatches.seven?(wire)
    assert OctetMatches.above_three?(wire)
    assert OctetMatches.enabled_count(wire) == {:match, %{count: 7, enabled: true}}
    assert OctetMatches.payload_seven?(binary_part(wire, 8, 2))
    assert OctetMatches.seven?(:not_a_binary) == false
    assert OctetMatches.enabled_count(:not_a_binary) == :no_match
    assert OctetMatches.seven?(binary_part(wire, 0, 8)) == false
  end

  laws "generated match predicates", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("match_lean")

    law framed_predicates_evaluate_the_guard_on_field_values(wire),
      requires: is_binary(wire) and byte_size(wire) >= 10,
      expects:
        (
          {count, _flag} = framed(wire)

          OctetMatches.seven?(wire) === (count == 7) and
            OctetMatches.above_three?(wire) === (count != nil and count > 3)
        ),
      proof: ~LEAN"""
      cases wire <;>
        simp [«framed_predicates_evaluate_the_guard_on_field_values:requires/1»,
          Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨bytes⟩⟩
      have long : 10 ≤ bytes.length := by
        simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size] at requires
        have short : ¬ (bytes.length : Int) < 10 := fun less => requires (Int.compare_eq_lt.mpr less)
        omega
      obtain ⟨head, a, b, rest, size, rfl⟩ := GridCodecProofs.MatchPredicates.splitAt bytes 8 long
      exact GridCodecProofs.MatchPredicates.framed head a b rest size
      """

    law payload_predicates_read_from_offset_zero(wire),
      requires: is_binary(wire),
      expects: OctetMatches.payload_seven?(wire) === (payload(wire) == 7),
      proof: ~LEAN"""
      cases wire <;>
        simp [«payload_predicates_read_from_offset_zero:requires/1», Erlang.erlang.«is_binary/1»]
          at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨bytes⟩⟩
      exact GridCodecProofs.MatchPredicates.payload bytes
      """

    law selectors_return_the_bound_fields(wire),
      requires: is_binary(wire) and byte_size(wire) >= 10,
      expects: OctetMatches.enabled_count(wire) === selected(framed(wire)),
      proof: ~LEAN"""
      cases wire <;>
        simp [«selectors_return_the_bound_fields:requires/1», Erlang.erlang.«is_binary/1»]
          at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨bytes⟩⟩
      have long : 10 ≤ bytes.length := by
        simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size] at requires
        have short : ¬ (bytes.length : Int) < 10 :=
          fun less => requires (Int.compare_eq_lt.mpr less)
        omega
      obtain ⟨head, a, b, rest, size, rfl⟩ := GridCodecProofs.MatchPredicates.splitAt bytes 8 long
      exact GridCodecProofs.MatchPredicates.selector head a b rest size
      """

    law predicates_reject_terms_too_short_for_their_fields(wire),
      requires: not is_binary(wire) or byte_size(wire) < 9,
      expects:
        OctetMatches.seven?(wire) === false and OctetMatches.above_three?(wire) === false,
      proof: ~LEAN"""
      exact GridCodecProofs.MatchPredicates.shortPredicates wire requires
      """

    law selectors_reject_terms_too_short_for_their_fields(wire),
      requires: not is_binary(wire) or byte_size(wire) < 10,
      expects: OctetMatches.enabled_count(wire) === :no_match,
      proof: ~LEAN"""
      exact GridCodecProofs.MatchPredicates.shortSelector wire requires
      """
  end
end
