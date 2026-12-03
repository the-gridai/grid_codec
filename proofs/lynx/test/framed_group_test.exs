defmodule GridCodec.Lynx.FramedGroupTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Group

  defp observe(bytes), do: {:ok, %{payload: bytes}}

  defp outcome(input) do
    try do
      {:ok, Group.parse_framed_with_rest!(input, &observe/1)}
    catch
      :error, %ArgumentError{message: message} -> {:argument_error, message}
    end
  end

  # An independent reading of the wire format: it slices with binary_part/3
  # instead of matching, builds entries on the way back instead of reversing an
  # accumulator, and computes the count from octets.
  defp reference(<<a, b, c, d, body::binary>>) do
    reference_frames(body, a + 256 * b + 65_536 * c + 16_777_216 * d)
  end

  defp reference(input) do
    {:argument_error, "Framed group binary too short: #{byte_size(input)} bytes, need at least 4"}
  end

  defp reference_frames(body, 0), do: {:ok, {[], body}}

  defp reference_frames(<<lo, hi, rest::binary>> = body, count) do
    size = lo + 256 * hi

    if size <= byte_size(rest) do
      case reference_frames(binary_part(rest, size, byte_size(rest) - size), count - 1) do
        {:ok, {entries, tail}} ->
          {:ok, {[%{payload: binary_part(rest, 0, size)} | entries], tail}}

        failure ->
          failure
      end
    else
      insufficient(body, count)
    end
  end

  defp reference_frames(body, count), do: insufficient(body, count)

  defp insufficient(body, count) do
    {:argument_error,
     "Insufficient framed group data: #{count} entries remaining, #{byte_size(body)} bytes left"}
  end

  laws "length-prefixed group walking",
    options: [maxRecDepth: 8192, maxHeartbeats: 2_000_000] do
    prelude "lean"
    postlude("framed_group_lean")

    # Every interpolated value in these paths is an integer.
    cutoff &String.Chars.Atom.to_string/1
    cutoff &String.Chars.BitString.to_string/1
    cutoff &String.Chars.Date.to_string/1
    cutoff &String.Chars.DateTime.to_string/1
    cutoff &String.Chars.Decimal.to_string/1
    cutoff &String.Chars.Float.to_string/1
    cutoff &String.Chars.List.to_string/1
    cutoff &String.Chars.NaiveDateTime.to_string/1
    cutoff &String.Chars.Time.to_string/1
    cutoff &String.Chars.URI.to_string/1
    cutoff &String.Chars.Version.to_string/1
    cutoff &String.Chars.Version.Requirement.to_string/1

    cutoff &Enumerable.reduce/3
    cutoff &Enum.reduce_range/5

    termination_suffix &ArgumentError.exception/1, ~LEAN"""
    termination_by match _0 with
      | .bitstring _ 0 _ => 1
      | _ => 0
    decreasing_by decide
    """

    termination_suffix &Group.decode_framed_entries/4, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.reference_frames/2, ~LEAN"partial_fixpoint"

    law framed_group_walk_matches_the_wire_format(input),
      requires: is_binary(input),
      expects: outcome(input) === reference(input),
      proof: ~LEAN"""
      cases input <;>
        simp [«framed_group_walk_matches_the_wire_format:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      have aligned : last = 0 := by
        by_cases aligned : last = 0
        · exact aligned
        · simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨wire⟩⟩
      refine ⟨1, fun depth enough => ?_⟩
      obtain ⟨extra, rfl⟩ : ∃ extra, depth = extra + 1 := ⟨depth - 1, by omega⟩
      change Lynx.apply «framed_group_walk_matches_the_wire_format:ensures/1»
        Erlang.program.fun_table (extra + 1) (GridCodecProofs.wireBytes wire) = _
      simpa only [Lynx.apply_eq, «framed_group_walk_matches_the_wire_format:ensures/1»] using
        GridCodecProofs.FramedGroupWalk.law extra wire
      """
  end
end
