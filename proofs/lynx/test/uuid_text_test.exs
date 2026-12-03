defmodule GridCodec.Lynx.UuidTextTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.{UUID, UUIDString}

  input = Macro.var(:input, __MODULE__)
  offset = Macro.var(:offset, __MODULE__)
  raw_getter = UUID.getter_ast({:^, [], [offset]}, :little, input)
  text_getter = UUIDString.getter_ast({:^, [], [offset]}, :little, input)

  # The getters compiled into codecs for a UUID field at `offset`.
  defp raw_get(unquote(input), unquote(offset)), do: unquote(raw_getter)
  defp text_get(unquote(input), unquote(offset)), do: unquote(text_getter)

  defp complete_field?(input, offset) do
    is_binary(input) and is_integer(offset) and offset >= 0 and offset + 16 <= byte_size(input)
  end

  # The 16 bytes at `offset`, or nil when they are all zero.
  defp raw_reference(input, offset) do
    field = binary_part(input, offset, 16)
    if field == <<0::128>>, do: nil, else: field
  end

  defp text_reference(input, offset) do
    case raw_reference(input, offset) do
      nil -> nil
      field -> UUIDString.format_uuid(field)
    end
  end

  # A lowercase hexadecimal digit.
  def digit(n) when n < 10, do: ?0 + n
  def digit(n), do: ?a + (n - 10)

  def nibble?(n), do: is_integer(n) and n >= 0 and n < 16

  test "the formatter agrees with the reference on the BEAM" do
    for bytes <- [<<0::128>>, <<-1::128>>, :crypto.strong_rand_bytes(16)] do
      assert UUIDString.format_uuid(bytes) ==
               bytes |> Base.encode16(case: :lower) |> dashed()
    end
  end

  defp dashed(<<a::binary-8, b::binary-4, c::binary-4, d::binary-4, e::binary-12>>),
    do: Enum.join([a, b, c, d, e], "-")

  test "the getters agree with the references on the BEAM" do
    uuid =
      <<0x55, 0x0E, 0x84, 0, 0xE2, 0x9B, 0x41, 0xD4, 0xA7, 0x16, 0x44, 0x66, 0x55, 0x44, 0, 0>>

    for input <- [<<9, uuid::binary, 7>>, <<9, 0::128, 7>>], endian <- [:little, :big] do
      assert UUID.get_value(input, 1, endian) === raw_reference(input, 1)
      assert raw_get(input, 1) === raw_reference(input, 1)
      assert UUIDString.get_value(input, 1, endian) === text_reference(input, 1)
      assert text_get(input, 1) === text_reference(input, 1)
    end
  end

  laws "UUID text", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("uuid_text_lean")

    law formatting_writes_each_nibble_as_a_lowercase_hex_digit(
          n1,
          n2,
          n3,
          n4,
          n5,
          n6,
          n7,
          n8,
          n9,
          n10,
          n11,
          n12,
          n13,
          n14,
          n15,
          n16,
          n17,
          n18,
          n19,
          n20,
          n21,
          n22,
          n23,
          n24,
          n25,
          n26,
          n27,
          n28,
          n29,
          n30,
          n31,
          n32
        ),
        requires:
          nibble?(n1) and nibble?(n2) and nibble?(n3) and nibble?(n4) and nibble?(n5) and
            nibble?(n6) and nibble?(n7) and nibble?(n8) and nibble?(n9) and nibble?(n10) and
            nibble?(n11) and nibble?(n12) and nibble?(n13) and nibble?(n14) and nibble?(n15) and
            nibble?(n16) and nibble?(n17) and nibble?(n18) and nibble?(n19) and nibble?(n20) and
            nibble?(n21) and nibble?(n22) and nibble?(n23) and nibble?(n24) and nibble?(n25) and
            nibble?(n26) and nibble?(n27) and nibble?(n28) and nibble?(n29) and nibble?(n30) and
            nibble?(n31) and nibble?(n32),
        expects:
          UUIDString.format_uuid(
            <<n1::4, n2::4, n3::4, n4::4, n5::4, n6::4, n7::4, n8::4, n9::4, n10::4, n11::4,
              n12::4, n13::4, n14::4, n15::4, n16::4, n17::4, n18::4, n19::4, n20::4, n21::4,
              n22::4, n23::4, n24::4, n25::4, n26::4, n27::4, n28::4, n29::4, n30::4, n31::4,
              n32::4>>
          ) ===
            <<digit(n1), digit(n2), digit(n3), digit(n4), digit(n5), digit(n6), digit(n7),
              digit(n8), ?-, digit(n9), digit(n10), digit(n11), digit(n12), ?-, digit(n13),
              digit(n14), digit(n15), digit(n16), ?-, digit(n17), digit(n18), digit(n19),
              digit(n20), ?-, digit(n21), digit(n22), digit(n23), digit(n24), digit(n25),
              digit(n26), digit(n27), digit(n28), digit(n29), digit(n30), digit(n31), digit(n32)>>,
        proof: ~LEAN"""
        simp only [«formatting_writes_each_nibble_as_a_lowercase_hex_digit:requires/32»,
          Lynx.Term.true, Lynx.Except.andAlso_eq_true] at requires
        obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩, h12⟩, h13⟩, h14⟩, h15⟩, h16⟩, h17⟩, h18⟩, h19⟩, h20⟩, h21⟩, h22⟩, h23⟩, h24⟩, h25⟩, h26⟩, h27⟩, h28⟩, h29⟩, h30⟩, h31⟩, h32⟩ := requires
        obtain ⟨n1, s1, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h1)
        obtain ⟨n2, s2, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h2)
        obtain ⟨n3, s3, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h3)
        obtain ⟨n4, s4, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h4)
        obtain ⟨n5, s5, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h5)
        obtain ⟨n6, s6, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h6)
        obtain ⟨n7, s7, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h7)
        obtain ⟨n8, s8, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h8)
        obtain ⟨n9, s9, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h9)
        obtain ⟨n10, s10, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h10)
        obtain ⟨n11, s11, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h11)
        obtain ⟨n12, s12, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h12)
        obtain ⟨n13, s13, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h13)
        obtain ⟨n14, s14, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h14)
        obtain ⟨n15, s15, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h15)
        obtain ⟨n16, s16, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h16)
        obtain ⟨n17, s17, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h17)
        obtain ⟨n18, s18, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h18)
        obtain ⟨n19, s19, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h19)
        obtain ⟨n20, s20, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h20)
        obtain ⟨n21, s21, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h21)
        obtain ⟨n22, s22, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h22)
        obtain ⟨n23, s23, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h23)
        obtain ⟨n24, s24, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h24)
        obtain ⟨n25, s25, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h25)
        obtain ⟨n26, s26, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h26)
        obtain ⟨n27, s27, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h27)
        obtain ⟨n28, s28, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h28)
        obtain ⟨n29, s29, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h29)
        obtain ⟨n30, s30, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h30)
        obtain ⟨n31, s31, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h31)
        obtain ⟨n32, s32, rfl⟩ := GridCodecProofs.UuidText.nibbleOf _ (by simpa [Lynx.Term.true] using h32)
        clear h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15 h16 h17 h18 h19 h20 h21 h22 h23 h24 h25 h26 h27 h28 h29 h30 h31 h32
        simp only [«formatting_writes_each_nibble_as_a_lowercase_hex_digit:ensures/32»,
          GridCodecProofs.UuidText.segment4, GridCodecProofs.UuidText.bind_ok,
          Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        simp only [Elixir.GridCodec.Types.UUIDString.«format_uuid/1»,
          GridCodecProofs.UuidText.extractNibble _ s1, GridCodecProofs.UuidText.extractNibble _ s2,
          GridCodecProofs.UuidText.extractNibble _ s3, GridCodecProofs.UuidText.extractNibble _ s4,
          GridCodecProofs.UuidText.extractNibble _ s5, GridCodecProofs.UuidText.extractNibble _ s6,
          GridCodecProofs.UuidText.extractNibble _ s7, GridCodecProofs.UuidText.extractNibble _ s8,
          GridCodecProofs.UuidText.extractNibble _ s9, GridCodecProofs.UuidText.extractNibble _ s10,
          GridCodecProofs.UuidText.extractNibble _ s11, GridCodecProofs.UuidText.extractNibble _ s12,
          GridCodecProofs.UuidText.extractNibble _ s13, GridCodecProofs.UuidText.extractNibble _ s14,
          GridCodecProofs.UuidText.extractNibble _ s15, GridCodecProofs.UuidText.extractNibble _ s16,
          GridCodecProofs.UuidText.extractNibble _ s17, GridCodecProofs.UuidText.extractNibble _ s18,
          GridCodecProofs.UuidText.extractNibble _ s19, GridCodecProofs.UuidText.extractNibble _ s20,
          GridCodecProofs.UuidText.extractNibble _ s21, GridCodecProofs.UuidText.extractNibble _ s22,
          GridCodecProofs.UuidText.extractNibble _ s23, GridCodecProofs.UuidText.extractNibble _ s24,
          GridCodecProofs.UuidText.extractNibble _ s25, GridCodecProofs.UuidText.extractNibble _ s26,
          GridCodecProofs.UuidText.extractNibble _ s27, GridCodecProofs.UuidText.extractNibble _ s28,
          GridCodecProofs.UuidText.extractNibble _ s29, GridCodecProofs.UuidText.extractNibble _ s30,
          GridCodecProofs.UuidText.extractNibble _ s31, GridCodecProofs.UuidText.extractLastNibble _ s32,
          GridCodecProofs.UuidText.endOfBits]
        simp only [GridCodecProofs.UuidText.hexBlock, GridCodecProofs.UuidText.digitEq,
          GridCodecProofs.UuidText.segment8,
          GridCodecProofs.UuidText.bind_ok, Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        exact Erlang.erlang.«=:=/2_self» _
        """

    law raw_uuid_getters_return_the_field_or_nil(input, offset, endian),
      requires: complete_field?(input, offset),
      expects:
        UUID.get_value(input, offset, endian) === raw_reference(input, offset) and
          raw_get(input, offset) === raw_reference(input, offset),
      proof: ~LEAN"""
      obtain ⟨bytes, index, rfl, rfl, fits⟩ :=
        GridCodecProofs.UuidText.completeField input offset requires
      obtain ⟨value, reference⟩ := GridCodecProofs.UuidText.rawReference bytes index fits
      simp [«raw_uuid_getters_return_the_field_or_nil:ensures/3»,
        GridCodecProofs.UuidText.rawValue bytes index endian fits,
        GridCodecProofs.UuidText.rawGet bytes index fits, reference, Erlang.erlang.«=:=/2_self»]
      """

    law text_uuid_getters_format_the_field_or_return_nil(input, offset, endian),
      requires: complete_field?(input, offset),
      expects:
        UUIDString.get_value(input, offset, endian) === text_reference(input, offset) and
          text_get(input, offset) === text_reference(input, offset),
      proof: ~LEAN"""
      obtain ⟨bytes, index, rfl, rfl, fits⟩ :=
        GridCodecProofs.UuidText.completeField input offset requires
      obtain ⟨value, reference⟩ := GridCodecProofs.UuidText.textReference bytes index fits
      simp [«text_uuid_getters_format_the_field_or_return_nil:ensures/3»,
        GridCodecProofs.UuidText.textValue bytes index endian fits,
        GridCodecProofs.UuidText.textGet bytes index fits, reference, Erlang.erlang.«=:=/2_self»]
      """
  end
end
