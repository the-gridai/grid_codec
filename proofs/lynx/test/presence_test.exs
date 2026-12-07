defmodule GridCodec.Lynx.PresenceTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.PresenceOctets

  # Independent layout: four octets, 0xFF is the null sentinel.
  # id is required, level is the constant 3, count defaults to 5, plain is
  # optional, and the virtual cache is never on the wire.
  defp nullable(255), do: nil
  defp nullable(byte), do: byte
  defp defaulted(255), do: 5
  defp defaulted(byte), do: byte

  def decoded(<<255, _level, _count, _plain, _::binary>>),
    do: {:error, {:required_field_absent, :id}}

  # Key order does not matter on the BEAM; this one matches the generated
  # decoder's map literal so Lean compares the maps entry by entry.
  def decoded(<<id, _level, count, plain, _::binary>>),
    do:
      {:ok,
       %PresenceOctets{
         cache: %{},
         id: id,
         level: 3,
         count: defaulted(count),
         plain: nullable(plain)
       }}

  test "presence rules hold on the BEAM" do
    for wire <- [<<1, 9, 255, 255>>, <<255, 3, 7, 8>>, <<4, 3, 7, 8, 9>>] do
      assert PresenceOctets.decode(wire, header: false) == decoded(wire)
    end

    assert PresenceOctets.encode(%PresenceOctets{id: 1, level: 9, count: nil}, header: false) ==
             {:ok, <<1, 3, 255, 255>>}

    assert {:error, _} = PresenceOctets.encode(%PresenceOctets{id: nil}, header: false)

    assert PresenceOctets.encode(%PresenceOctets{id: 4, level: :any, cache: :any}, header: false) ==
             {:ok, <<4, 3, 5, 255>>}
  end

  laws "field presence", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("presence_lean")
    cutoff &Kernel.inspect/1
    cutoff &Kernel.inspect/2
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1
    cutoff &Exception.message/1
    cutoff &Exception.normalize/3
    cutoff &IO.warn/1
    cutoff &GridCodec.ValidationError.field_from_argument_error/1

    law decode_applies_presence_rules(wire),
      requires: is_binary(wire) and byte_size(wire) >= 4,
      ensures: PresenceOctets.decode(wire, header: false) === decoded(wire),
      proof: ~LEAN"""
      cases wire <;>
        simp [«decode_applies_presence_rules:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨bytes⟩⟩
      have long : 4 ≤ bytes.length := by
        simp [Erlang.erlang.«byte_size/1», Erlang.erlang.«>=/2», ByteArray.size] at requires
        have short : ¬ (bytes.length : Int) < 4 := fun less => requires (Int.compare_eq_lt.mpr less)
        omega
      match bytes, long with
      | a :: b :: c :: d :: rest, _ => exact GridCodecProofs.Presence.decode a b c d rest
      """

    law encode_applies_presence_rules(id, count, plain, level, cache),
      requires:
        is_integer(id) and id >= 0 and id <= 254 and is_integer(count) and count >= 0 and
          count <= 255 and is_integer(plain) and plain >= 0 and plain <= 255,
      ensures:
        PresenceOctets.encode(
          %PresenceOctets{
            id: id,
            level: level,
            count: nullable(count),
            plain: nullable(plain),
            cache: cache
          },
          header: false
        ) === {:ok, <<id, 3, count, plain>>},
      proof: ~LEAN"""
      cases id <;> simp [«encode_applies_presence_rules:requires/5», Erlang.erlang.«is_integer/1»]
        at requires
      rename_i i
      cases count <;> simp at requires
      rename_i c
      cases plain <;> simp at requires
      rename_i p
      refine ⟨0, fun depth _ => ?_⟩
      change «encode_applies_presence_rules:ensures/5» (Lynx.Dispatcher.ofTable [] depth)
        (.integer i) (.integer c) (.integer p) level cache = _
      exact GridCodecProofs.Presence.encode _ i c p level cache requires.1 requires.2.1
        requires.2.2.1.1.1 requires.2.2.1.1.2 requires.2.2.1.2 requires.2.2.2
      """
  end
end
