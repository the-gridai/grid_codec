defmodule GridCodec.Lynx.UuidTextTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.Types.UserId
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

  data = Macro.var(:data, __MODULE__)
  field = Macro.var(:field, __MODULE__)
  raw_writer = UUID.encode_ast(:id, nil, :little, data)
  text_writer = UUIDString.encode_ast(:id, nil, :little, data)
  prefixed_writer = UserId.encode_ast(:id, nil, :little, data)
  raw_decoder = UUID.decode_value_ast(field)
  text_decoder = UUIDString.decode_value_ast(field)
  prefixed_decoder = UserId.decode_value_ast(field)
  prefixed_getter = UserId.getter_ast({:^, [], [offset]}, :little, input)

  # The field writers, value decoders and getter compiled into codecs.
  defp raw_put(unquote(data)), do: <<unquote(raw_writer)>>
  defp text_put(unquote(data)), do: <<unquote(text_writer)>>
  defp prefixed_put(unquote(data)), do: <<unquote(prefixed_writer)>>
  defp raw_decode(unquote(field)), do: unquote(raw_decoder)
  defp text_decode(unquote(field)), do: unquote(text_decoder)
  defp prefixed_decode(unquote(field)), do: unquote(prefixed_decoder)
  defp prefixed_get(unquote(input), unquote(offset)), do: unquote(prefixed_getter)

  defp raw_or_nil?(value), do: is_nil(value) or (is_binary(value) and byte_size(value) == 16)
  defp uuid?(field), do: is_binary(field) and byte_size(field) == 16
  defp prefixed?(field), do: is_binary(field) and byte_size(field) == 17

  defp complete_prefixed?(input, offset) do
    is_binary(input) and is_integer(offset) and offset >= 0 and offset + 17 <= byte_size(input)
  end

  defp prefixed_reference(input, offset) do
    <<tag>> = binary_part(input, offset, 1)
    uuid = binary_part(input, offset + 1, 16)
    if tag == 0 and uuid == <<0::128>>, do: nil, else: "user-" <> UUIDString.format_uuid(uuid)
  end

  def byte?(b), do: is_integer(b) and b >= 0 and b < 256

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

  # The value of a hexadecimal digit in either case.
  def value(c) when c >= ?0 and c <= ?9, do: c - ?0
  def value(c) when c >= ?a and c <= ?f, do: c - ?a + 10
  def value(c), do: c - ?A + 10

  def hex?(c),
    do:
      is_integer(c) and ((c >= ?0 and c <= ?9) or (c >= ?a and c <= ?f) or (c >= ?A and c <= ?F))

  def nibble?(n), do: is_integer(n) and n >= 0 and n < 16

  test "the formatter agrees with the reference on the BEAM" do
    for bytes <- [<<0::128>>, <<-1::128>>, :crypto.strong_rand_bytes(16)] do
      assert UUIDString.format_uuid(bytes) ==
               bytes |> Base.encode16(case: :lower) |> dashed()
    end
  end

  defp dashed(<<a::binary-8, b::binary-4, c::binary-4, d::binary-4, e::binary-12>>),
    do: Enum.join([a, b, c, d, e], "-")

  test "the parsers agree with the reference on the BEAM" do
    for bytes <- [<<0::128>>, <<-1::128>>, :crypto.strong_rand_bytes(16)],
        text <- [UUIDString.format_uuid(bytes), String.upcase(UUIDString.format_uuid(bytes))] do
      digits = String.replace(text, "-", "")
      expected = for <<c <- digits>>, into: <<>>, do: <<value(c)::4>>
      assert expected == bytes
      assert UUIDString.parse_uuid_string!(text) == expected
      assert UUIDString.parse_uuid_nodash!(digits) == expected
    end
  end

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
    # Writers only interpolate rejected values into their error messages.
    cutoff &Kernel.inspect/1
    cutoff &ArgumentError.exception/1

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

    law dashed_parsing_reads_each_hex_digit_as_a_nibble(
          c1,
          c2,
          c3,
          c4,
          c5,
          c6,
          c7,
          c8,
          c9,
          c10,
          c11,
          c12,
          c13,
          c14,
          c15,
          c16,
          c17,
          c18,
          c19,
          c20,
          c21,
          c22,
          c23,
          c24,
          c25,
          c26,
          c27,
          c28,
          c29,
          c30,
          c31,
          c32
        ),
        requires:
          hex?(c1) and hex?(c2) and hex?(c3) and hex?(c4) and hex?(c5) and hex?(c6) and hex?(c7) and
            hex?(c8) and hex?(c9) and hex?(c10) and hex?(c11) and hex?(c12) and hex?(c13) and
            hex?(c14) and hex?(c15) and hex?(c16) and hex?(c17) and hex?(c18) and hex?(c19) and
            hex?(c20) and hex?(c21) and hex?(c22) and hex?(c23) and hex?(c24) and hex?(c25) and
            hex?(c26) and hex?(c27) and hex?(c28) and hex?(c29) and hex?(c30) and hex?(c31) and
            hex?(c32),
        expects:
          UUIDString.parse_uuid_string!(
            <<c1, c2, c3, c4, c5, c6, c7, c8, ?-, c9, c10, c11, c12, ?-, c13, c14, c15, c16, ?-,
              c17, c18, c19, c20, ?-, c21, c22, c23, c24, c25, c26, c27, c28, c29, c30, c31, c32>>
          ) ===
            <<value(c1)::4, value(c2)::4, value(c3)::4, value(c4)::4, value(c5)::4, value(c6)::4,
              value(c7)::4, value(c8)::4, value(c9)::4, value(c10)::4, value(c11)::4,
              value(c12)::4, value(c13)::4, value(c14)::4, value(c15)::4, value(c16)::4,
              value(c17)::4, value(c18)::4, value(c19)::4, value(c20)::4, value(c21)::4,
              value(c22)::4, value(c23)::4, value(c24)::4, value(c25)::4, value(c26)::4,
              value(c27)::4, value(c28)::4, value(c29)::4, value(c30)::4, value(c31)::4,
              value(c32)::4>>,
        proof: ~LEAN"""
        simp only [«dashed_parsing_reads_each_hex_digit_as_a_nibble:requires/32»,
          Lynx.Term.true, Lynx.Except.andAlso_eq_true] at requires
        obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩, h12⟩, h13⟩, h14⟩, h15⟩, h16⟩, h17⟩, h18⟩, h19⟩, h20⟩, h21⟩, h22⟩, h23⟩, h24⟩, h25⟩, h26⟩, h27⟩, h28⟩, h29⟩, h30⟩, h31⟩, h32⟩ := requires
        obtain ⟨c1, rfl, x1⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h1)
        obtain ⟨c2, rfl, x2⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h2)
        obtain ⟨c3, rfl, x3⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h3)
        obtain ⟨c4, rfl, x4⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h4)
        obtain ⟨c5, rfl, x5⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h5)
        obtain ⟨c6, rfl, x6⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h6)
        obtain ⟨c7, rfl, x7⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h7)
        obtain ⟨c8, rfl, x8⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h8)
        obtain ⟨c9, rfl, x9⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h9)
        obtain ⟨c10, rfl, x10⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h10)
        obtain ⟨c11, rfl, x11⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h11)
        obtain ⟨c12, rfl, x12⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h12)
        obtain ⟨c13, rfl, x13⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h13)
        obtain ⟨c14, rfl, x14⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h14)
        obtain ⟨c15, rfl, x15⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h15)
        obtain ⟨c16, rfl, x16⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h16)
        obtain ⟨c17, rfl, x17⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h17)
        obtain ⟨c18, rfl, x18⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h18)
        obtain ⟨c19, rfl, x19⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h19)
        obtain ⟨c20, rfl, x20⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h20)
        obtain ⟨c21, rfl, x21⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h21)
        obtain ⟨c22, rfl, x22⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h22)
        obtain ⟨c23, rfl, x23⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h23)
        obtain ⟨c24, rfl, x24⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h24)
        obtain ⟨c25, rfl, x25⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h25)
        obtain ⟨c26, rfl, x26⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h26)
        obtain ⟨c27, rfl, x27⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h27)
        obtain ⟨c28, rfl, x28⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h28)
        obtain ⟨c29, rfl, x29⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h29)
        obtain ⟨c30, rfl, x30⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h30)
        obtain ⟨c31, rfl, x31⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h31)
        obtain ⟨c32, rfl, x32⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h32)
        clear h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15 h16 h17 h18 h19 h20 h21 h22 h23 h24 h25 h26 h27 h28 h29 h30 h31 h32
        have b1 : c1 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x1; omega
        have b2 : c2 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x2; omega
        have b3 : c3 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x3; omega
        have b4 : c4 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x4; omega
        have b5 : c5 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x5; omega
        have b6 : c6 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x6; omega
        have b7 : c7 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x7; omega
        have b8 : c8 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x8; omega
        have b9 : c9 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x9; omega
        have b10 : c10 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x10; omega
        have b11 : c11 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x11; omega
        have b12 : c12 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x12; omega
        have b13 : c13 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x13; omega
        have b14 : c14 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x14; omega
        have b15 : c15 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x15; omega
        have b16 : c16 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x16; omega
        have b17 : c17 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x17; omega
        have b18 : c18 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x18; omega
        have b19 : c19 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x19; omega
        have b20 : c20 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x20; omega
        have b21 : c21 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x21; omega
        have b22 : c22 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x22; omega
        have b23 : c23 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x23; omega
        have b24 : c24 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x24; omega
        have b25 : c25 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x25; omega
        have b26 : c26 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x26; omega
        have b27 : c27 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x27; omega
        have b28 : c28 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x28; omega
        have b29 : c29 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x29; omega
        have b30 : c30 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x30; omega
        have b31 : c31 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x31; omega
        have b32 : c32 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x32; omega
        simp only [«dashed_parsing_reads_each_hex_digit_as_a_nibble:ensures/32»,
          GridCodecProofs.UuidText.segment8, GridCodecProofs.UuidText.bind_ok,
          Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        simp only [Elixir.GridCodec.Types.UUIDString.«parse_uuid_string!/1»,
          GridCodecProofs.UuidText.extractByte _ b1, GridCodecProofs.UuidText.extractByte _ b2, GridCodecProofs.UuidText.extractByte _ b3, GridCodecProofs.UuidText.extractByte _ b4, GridCodecProofs.UuidText.extractByte _ b5, GridCodecProofs.UuidText.extractByte _ b6, GridCodecProofs.UuidText.extractByte _ b7, GridCodecProofs.UuidText.extractByte _ b8, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b9, GridCodecProofs.UuidText.extractByte _ b10, GridCodecProofs.UuidText.extractByte _ b11, GridCodecProofs.UuidText.extractByte _ b12, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b13, GridCodecProofs.UuidText.extractByte _ b14, GridCodecProofs.UuidText.extractByte _ b15, GridCodecProofs.UuidText.extractByte _ b16, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b17, GridCodecProofs.UuidText.extractByte _ b18, GridCodecProofs.UuidText.extractByte _ b19, GridCodecProofs.UuidText.extractByte _ b20, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b21, GridCodecProofs.UuidText.extractByte _ b22, GridCodecProofs.UuidText.extractByte _ b23, GridCodecProofs.UuidText.extractByte _ b24, GridCodecProofs.UuidText.extractByte _ b25, GridCodecProofs.UuidText.extractByte _ b26, GridCodecProofs.UuidText.extractByte _ b27, GridCodecProofs.UuidText.extractByte _ b28, GridCodecProofs.UuidText.extractByte _ b29, GridCodecProofs.UuidText.extractByte _ b30, GridCodecProofs.UuidText.extractByte _ b31, GridCodecProofs.UuidText.extractLastByte _ b32, GridCodecProofs.UuidText.endOfBits]
        simp only [GridCodecProofs.UuidText.unhexBlock _ x1, GridCodecProofs.UuidText.unhexBlock _ x2, GridCodecProofs.UuidText.unhexBlock _ x3, GridCodecProofs.UuidText.unhexBlock _ x4, GridCodecProofs.UuidText.unhexBlock _ x5, GridCodecProofs.UuidText.unhexBlock _ x6, GridCodecProofs.UuidText.unhexBlock _ x7, GridCodecProofs.UuidText.unhexBlock _ x8, GridCodecProofs.UuidText.unhexBlock _ x9, GridCodecProofs.UuidText.unhexBlock _ x10, GridCodecProofs.UuidText.unhexBlock _ x11, GridCodecProofs.UuidText.unhexBlock _ x12, GridCodecProofs.UuidText.unhexBlock _ x13, GridCodecProofs.UuidText.unhexBlock _ x14, GridCodecProofs.UuidText.unhexBlock _ x15, GridCodecProofs.UuidText.unhexBlock _ x16, GridCodecProofs.UuidText.unhexBlock _ x17, GridCodecProofs.UuidText.unhexBlock _ x18, GridCodecProofs.UuidText.unhexBlock _ x19, GridCodecProofs.UuidText.unhexBlock _ x20, GridCodecProofs.UuidText.unhexBlock _ x21, GridCodecProofs.UuidText.unhexBlock _ x22, GridCodecProofs.UuidText.unhexBlock _ x23, GridCodecProofs.UuidText.unhexBlock _ x24, GridCodecProofs.UuidText.unhexBlock _ x25, GridCodecProofs.UuidText.unhexBlock _ x26, GridCodecProofs.UuidText.unhexBlock _ x27, GridCodecProofs.UuidText.unhexBlock _ x28, GridCodecProofs.UuidText.unhexBlock _ x29, GridCodecProofs.UuidText.unhexBlock _ x30, GridCodecProofs.UuidText.unhexBlock _ x31, GridCodecProofs.UuidText.unhexBlock _ x32,
          GridCodecProofs.UuidText.valueEq _ x1, GridCodecProofs.UuidText.valueEq _ x2, GridCodecProofs.UuidText.valueEq _ x3, GridCodecProofs.UuidText.valueEq _ x4, GridCodecProofs.UuidText.valueEq _ x5, GridCodecProofs.UuidText.valueEq _ x6, GridCodecProofs.UuidText.valueEq _ x7, GridCodecProofs.UuidText.valueEq _ x8, GridCodecProofs.UuidText.valueEq _ x9, GridCodecProofs.UuidText.valueEq _ x10, GridCodecProofs.UuidText.valueEq _ x11, GridCodecProofs.UuidText.valueEq _ x12, GridCodecProofs.UuidText.valueEq _ x13, GridCodecProofs.UuidText.valueEq _ x14, GridCodecProofs.UuidText.valueEq _ x15, GridCodecProofs.UuidText.valueEq _ x16, GridCodecProofs.UuidText.valueEq _ x17, GridCodecProofs.UuidText.valueEq _ x18, GridCodecProofs.UuidText.valueEq _ x19, GridCodecProofs.UuidText.valueEq _ x20, GridCodecProofs.UuidText.valueEq _ x21, GridCodecProofs.UuidText.valueEq _ x22, GridCodecProofs.UuidText.valueEq _ x23, GridCodecProofs.UuidText.valueEq _ x24, GridCodecProofs.UuidText.valueEq _ x25, GridCodecProofs.UuidText.valueEq _ x26, GridCodecProofs.UuidText.valueEq _ x27, GridCodecProofs.UuidText.valueEq _ x28, GridCodecProofs.UuidText.valueEq _ x29, GridCodecProofs.UuidText.valueEq _ x30, GridCodecProofs.UuidText.valueEq _ x31, GridCodecProofs.UuidText.valueEq _ x32,
          GridCodecProofs.UuidText.segment4, GridCodecProofs.UuidText.bind_ok, Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        exact Erlang.erlang.«=:=/2_self» _
        """

    law undashed_parsing_reads_each_hex_digit_as_a_nibble(
          c1,
          c2,
          c3,
          c4,
          c5,
          c6,
          c7,
          c8,
          c9,
          c10,
          c11,
          c12,
          c13,
          c14,
          c15,
          c16,
          c17,
          c18,
          c19,
          c20,
          c21,
          c22,
          c23,
          c24,
          c25,
          c26,
          c27,
          c28,
          c29,
          c30,
          c31,
          c32
        ),
        requires:
          hex?(c1) and hex?(c2) and hex?(c3) and hex?(c4) and hex?(c5) and hex?(c6) and hex?(c7) and
            hex?(c8) and hex?(c9) and hex?(c10) and hex?(c11) and hex?(c12) and hex?(c13) and
            hex?(c14) and hex?(c15) and hex?(c16) and hex?(c17) and hex?(c18) and hex?(c19) and
            hex?(c20) and hex?(c21) and hex?(c22) and hex?(c23) and hex?(c24) and hex?(c25) and
            hex?(c26) and hex?(c27) and hex?(c28) and hex?(c29) and hex?(c30) and hex?(c31) and
            hex?(c32),
        expects:
          UUIDString.parse_uuid_nodash!(
            <<c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15, c16, c17, c18,
              c19, c20, c21, c22, c23, c24, c25, c26, c27, c28, c29, c30, c31, c32>>
          ) ===
            <<value(c1)::4, value(c2)::4, value(c3)::4, value(c4)::4, value(c5)::4, value(c6)::4,
              value(c7)::4, value(c8)::4, value(c9)::4, value(c10)::4, value(c11)::4,
              value(c12)::4, value(c13)::4, value(c14)::4, value(c15)::4, value(c16)::4,
              value(c17)::4, value(c18)::4, value(c19)::4, value(c20)::4, value(c21)::4,
              value(c22)::4, value(c23)::4, value(c24)::4, value(c25)::4, value(c26)::4,
              value(c27)::4, value(c28)::4, value(c29)::4, value(c30)::4, value(c31)::4,
              value(c32)::4>>,
        proof: ~LEAN"""
        simp only [«undashed_parsing_reads_each_hex_digit_as_a_nibble:requires/32»,
          Lynx.Term.true, Lynx.Except.andAlso_eq_true] at requires
        obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩, h12⟩, h13⟩, h14⟩, h15⟩, h16⟩, h17⟩, h18⟩, h19⟩, h20⟩, h21⟩, h22⟩, h23⟩, h24⟩, h25⟩, h26⟩, h27⟩, h28⟩, h29⟩, h30⟩, h31⟩, h32⟩ := requires
        obtain ⟨c1, rfl, x1⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h1)
        obtain ⟨c2, rfl, x2⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h2)
        obtain ⟨c3, rfl, x3⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h3)
        obtain ⟨c4, rfl, x4⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h4)
        obtain ⟨c5, rfl, x5⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h5)
        obtain ⟨c6, rfl, x6⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h6)
        obtain ⟨c7, rfl, x7⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h7)
        obtain ⟨c8, rfl, x8⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h8)
        obtain ⟨c9, rfl, x9⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h9)
        obtain ⟨c10, rfl, x10⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h10)
        obtain ⟨c11, rfl, x11⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h11)
        obtain ⟨c12, rfl, x12⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h12)
        obtain ⟨c13, rfl, x13⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h13)
        obtain ⟨c14, rfl, x14⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h14)
        obtain ⟨c15, rfl, x15⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h15)
        obtain ⟨c16, rfl, x16⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h16)
        obtain ⟨c17, rfl, x17⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h17)
        obtain ⟨c18, rfl, x18⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h18)
        obtain ⟨c19, rfl, x19⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h19)
        obtain ⟨c20, rfl, x20⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h20)
        obtain ⟨c21, rfl, x21⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h21)
        obtain ⟨c22, rfl, x22⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h22)
        obtain ⟨c23, rfl, x23⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h23)
        obtain ⟨c24, rfl, x24⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h24)
        obtain ⟨c25, rfl, x25⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h25)
        obtain ⟨c26, rfl, x26⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h26)
        obtain ⟨c27, rfl, x27⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h27)
        obtain ⟨c28, rfl, x28⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h28)
        obtain ⟨c29, rfl, x29⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h29)
        obtain ⟨c30, rfl, x30⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h30)
        obtain ⟨c31, rfl, x31⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h31)
        obtain ⟨c32, rfl, x32⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h32)
        clear h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15 h16 h17 h18 h19 h20 h21 h22 h23 h24 h25 h26 h27 h28 h29 h30 h31 h32
        have b1 : c1 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x1; omega
        have b2 : c2 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x2; omega
        have b3 : c3 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x3; omega
        have b4 : c4 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x4; omega
        have b5 : c5 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x5; omega
        have b6 : c6 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x6; omega
        have b7 : c7 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x7; omega
        have b8 : c8 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x8; omega
        have b9 : c9 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x9; omega
        have b10 : c10 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x10; omega
        have b11 : c11 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x11; omega
        have b12 : c12 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x12; omega
        have b13 : c13 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x13; omega
        have b14 : c14 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x14; omega
        have b15 : c15 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x15; omega
        have b16 : c16 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x16; omega
        have b17 : c17 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x17; omega
        have b18 : c18 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x18; omega
        have b19 : c19 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x19; omega
        have b20 : c20 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x20; omega
        have b21 : c21 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x21; omega
        have b22 : c22 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x22; omega
        have b23 : c23 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x23; omega
        have b24 : c24 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x24; omega
        have b25 : c25 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x25; omega
        have b26 : c26 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x26; omega
        have b27 : c27 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x27; omega
        have b28 : c28 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x28; omega
        have b29 : c29 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x29; omega
        have b30 : c30 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x30; omega
        have b31 : c31 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x31; omega
        have b32 : c32 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x32; omega
        simp only [«undashed_parsing_reads_each_hex_digit_as_a_nibble:ensures/32»,
          GridCodecProofs.UuidText.segment8, GridCodecProofs.UuidText.bind_ok,
          Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        simp only [Elixir.GridCodec.Types.UUIDString.«parse_uuid_nodash!/1»,
          GridCodecProofs.UuidText.extractByte _ b1, GridCodecProofs.UuidText.extractByte _ b2, GridCodecProofs.UuidText.extractByte _ b3, GridCodecProofs.UuidText.extractByte _ b4, GridCodecProofs.UuidText.extractByte _ b5, GridCodecProofs.UuidText.extractByte _ b6, GridCodecProofs.UuidText.extractByte _ b7, GridCodecProofs.UuidText.extractByte _ b8, GridCodecProofs.UuidText.extractByte _ b9, GridCodecProofs.UuidText.extractByte _ b10, GridCodecProofs.UuidText.extractByte _ b11, GridCodecProofs.UuidText.extractByte _ b12, GridCodecProofs.UuidText.extractByte _ b13, GridCodecProofs.UuidText.extractByte _ b14, GridCodecProofs.UuidText.extractByte _ b15, GridCodecProofs.UuidText.extractByte _ b16, GridCodecProofs.UuidText.extractByte _ b17, GridCodecProofs.UuidText.extractByte _ b18, GridCodecProofs.UuidText.extractByte _ b19, GridCodecProofs.UuidText.extractByte _ b20, GridCodecProofs.UuidText.extractByte _ b21, GridCodecProofs.UuidText.extractByte _ b22, GridCodecProofs.UuidText.extractByte _ b23, GridCodecProofs.UuidText.extractByte _ b24, GridCodecProofs.UuidText.extractByte _ b25, GridCodecProofs.UuidText.extractByte _ b26, GridCodecProofs.UuidText.extractByte _ b27, GridCodecProofs.UuidText.extractByte _ b28, GridCodecProofs.UuidText.extractByte _ b29, GridCodecProofs.UuidText.extractByte _ b30, GridCodecProofs.UuidText.extractByte _ b31, GridCodecProofs.UuidText.extractLastByte _ b32, GridCodecProofs.UuidText.endOfBits]
        simp only [GridCodecProofs.UuidText.unhexBlock _ x1, GridCodecProofs.UuidText.unhexBlock _ x2, GridCodecProofs.UuidText.unhexBlock _ x3, GridCodecProofs.UuidText.unhexBlock _ x4, GridCodecProofs.UuidText.unhexBlock _ x5, GridCodecProofs.UuidText.unhexBlock _ x6, GridCodecProofs.UuidText.unhexBlock _ x7, GridCodecProofs.UuidText.unhexBlock _ x8, GridCodecProofs.UuidText.unhexBlock _ x9, GridCodecProofs.UuidText.unhexBlock _ x10, GridCodecProofs.UuidText.unhexBlock _ x11, GridCodecProofs.UuidText.unhexBlock _ x12, GridCodecProofs.UuidText.unhexBlock _ x13, GridCodecProofs.UuidText.unhexBlock _ x14, GridCodecProofs.UuidText.unhexBlock _ x15, GridCodecProofs.UuidText.unhexBlock _ x16, GridCodecProofs.UuidText.unhexBlock _ x17, GridCodecProofs.UuidText.unhexBlock _ x18, GridCodecProofs.UuidText.unhexBlock _ x19, GridCodecProofs.UuidText.unhexBlock _ x20, GridCodecProofs.UuidText.unhexBlock _ x21, GridCodecProofs.UuidText.unhexBlock _ x22, GridCodecProofs.UuidText.unhexBlock _ x23, GridCodecProofs.UuidText.unhexBlock _ x24, GridCodecProofs.UuidText.unhexBlock _ x25, GridCodecProofs.UuidText.unhexBlock _ x26, GridCodecProofs.UuidText.unhexBlock _ x27, GridCodecProofs.UuidText.unhexBlock _ x28, GridCodecProofs.UuidText.unhexBlock _ x29, GridCodecProofs.UuidText.unhexBlock _ x30, GridCodecProofs.UuidText.unhexBlock _ x31, GridCodecProofs.UuidText.unhexBlock _ x32,
          GridCodecProofs.UuidText.valueEq _ x1, GridCodecProofs.UuidText.valueEq _ x2, GridCodecProofs.UuidText.valueEq _ x3, GridCodecProofs.UuidText.valueEq _ x4, GridCodecProofs.UuidText.valueEq _ x5, GridCodecProofs.UuidText.valueEq _ x6, GridCodecProofs.UuidText.valueEq _ x7, GridCodecProofs.UuidText.valueEq _ x8, GridCodecProofs.UuidText.valueEq _ x9, GridCodecProofs.UuidText.valueEq _ x10, GridCodecProofs.UuidText.valueEq _ x11, GridCodecProofs.UuidText.valueEq _ x12, GridCodecProofs.UuidText.valueEq _ x13, GridCodecProofs.UuidText.valueEq _ x14, GridCodecProofs.UuidText.valueEq _ x15, GridCodecProofs.UuidText.valueEq _ x16, GridCodecProofs.UuidText.valueEq _ x17, GridCodecProofs.UuidText.valueEq _ x18, GridCodecProofs.UuidText.valueEq _ x19, GridCodecProofs.UuidText.valueEq _ x20, GridCodecProofs.UuidText.valueEq _ x21, GridCodecProofs.UuidText.valueEq _ x22, GridCodecProofs.UuidText.valueEq _ x23, GridCodecProofs.UuidText.valueEq _ x24, GridCodecProofs.UuidText.valueEq _ x25, GridCodecProofs.UuidText.valueEq _ x26, GridCodecProofs.UuidText.valueEq _ x27, GridCodecProofs.UuidText.valueEq _ x28, GridCodecProofs.UuidText.valueEq _ x29, GridCodecProofs.UuidText.valueEq _ x30, GridCodecProofs.UuidText.valueEq _ x31, GridCodecProofs.UuidText.valueEq _ x32,
          GridCodecProofs.UuidText.segment4, GridCodecProofs.UuidText.bind_ok, Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        exact Erlang.erlang.«=:=/2_self» _
        """

    law raw_writers_store_the_field_or_zeros(value),
      requires: raw_or_nil?(value),
      expects:
        raw_put(%{id: value}) === if(value == nil, do: <<0::128>>, else: value) and
          raw_put(%{}) === <<0::128>>,
      proof: ~LEAN"""
      rcases GridCodecProofs.UuidText.rawOrNil value requires with rfl | ⟨bytes, size, rfl⟩
      · cbv
      · simp [«raw_writers_store_the_field_or_zeros:ensures/1», «raw_put/1»,
          GridCodecProofs.UuidText.idKey, GridCodecProofs.UuidText.wireNotAtom,
          GridCodecProofs.UuidText.segment16 bytes size, GridCodecProofs.UuidText.wireEqualsAtom,
          Lynx.Term.false, Erlang.erlang.«=:=/2_self»]
        cbv
      """

    law text_writers_store_raw_fields_or_zeros(value),
      requires: raw_or_nil?(value),
      expects:
        text_put(%{id: value}) === if(value == nil, do: <<0::128>>, else: value) and
          text_put(%{}) === <<0::128>>,
      proof: ~LEAN"""
      rcases GridCodecProofs.UuidText.rawOrNil value requires with rfl | ⟨bytes, size, rfl⟩
      · cbv
      · simp [«text_writers_store_raw_fields_or_zeros:ensures/1», «text_put/1»,
          GridCodecProofs.UuidText.idKey, GridCodecProofs.UuidText.wireNotAtom,
          GridCodecProofs.UuidText.tail16 bytes size,
          GridCodecProofs.UuidText.segment16 bytes size, GridCodecProofs.UuidText.wireEqualsAtom,
          Lynx.Term.false, Erlang.erlang.«=:=/2_self»]
        cbv
      """

    law text_writers_parse_dashed_text(
          c1,
          c2,
          c3,
          c4,
          c5,
          c6,
          c7,
          c8,
          c9,
          c10,
          c11,
          c12,
          c13,
          c14,
          c15,
          c16,
          c17,
          c18,
          c19,
          c20,
          c21,
          c22,
          c23,
          c24,
          c25,
          c26,
          c27,
          c28,
          c29,
          c30,
          c31,
          c32
        ),
        requires:
          hex?(c1) and hex?(c2) and hex?(c3) and hex?(c4) and hex?(c5) and hex?(c6) and hex?(c7) and
            hex?(c8) and hex?(c9) and hex?(c10) and hex?(c11) and hex?(c12) and hex?(c13) and
            hex?(c14) and hex?(c15) and hex?(c16) and hex?(c17) and hex?(c18) and hex?(c19) and
            hex?(c20) and hex?(c21) and hex?(c22) and hex?(c23) and hex?(c24) and hex?(c25) and
            hex?(c26) and hex?(c27) and hex?(c28) and hex?(c29) and hex?(c30) and hex?(c31) and
            hex?(c32),
        expects:
          text_put(%{
            id:
              <<c1, c2, c3, c4, c5, c6, c7, c8, ?-, c9, c10, c11, c12, ?-, c13, c14, c15, c16, ?-,
                c17, c18, c19, c20, ?-, c21, c22, c23, c24, c25, c26, c27, c28, c29, c30, c31,
                c32>>
          }) ===
            <<value(c1)::4, value(c2)::4, value(c3)::4, value(c4)::4, value(c5)::4, value(c6)::4,
              value(c7)::4, value(c8)::4, value(c9)::4, value(c10)::4, value(c11)::4,
              value(c12)::4, value(c13)::4, value(c14)::4, value(c15)::4, value(c16)::4,
              value(c17)::4, value(c18)::4, value(c19)::4, value(c20)::4, value(c21)::4,
              value(c22)::4, value(c23)::4, value(c24)::4, value(c25)::4, value(c26)::4,
              value(c27)::4, value(c28)::4, value(c29)::4, value(c30)::4, value(c31)::4,
              value(c32)::4>>,
        proof: ~LEAN"""
        simp only [«text_writers_parse_dashed_text:requires/32»,
          Lynx.Term.true, Lynx.Except.andAlso_eq_true] at requires
        obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩, h12⟩, h13⟩, h14⟩, h15⟩, h16⟩, h17⟩, h18⟩, h19⟩, h20⟩, h21⟩, h22⟩, h23⟩, h24⟩, h25⟩, h26⟩, h27⟩, h28⟩, h29⟩, h30⟩, h31⟩, h32⟩ := requires
        obtain ⟨c1, rfl, x1⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h1)
        obtain ⟨c2, rfl, x2⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h2)
        obtain ⟨c3, rfl, x3⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h3)
        obtain ⟨c4, rfl, x4⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h4)
        obtain ⟨c5, rfl, x5⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h5)
        obtain ⟨c6, rfl, x6⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h6)
        obtain ⟨c7, rfl, x7⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h7)
        obtain ⟨c8, rfl, x8⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h8)
        obtain ⟨c9, rfl, x9⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h9)
        obtain ⟨c10, rfl, x10⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h10)
        obtain ⟨c11, rfl, x11⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h11)
        obtain ⟨c12, rfl, x12⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h12)
        obtain ⟨c13, rfl, x13⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h13)
        obtain ⟨c14, rfl, x14⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h14)
        obtain ⟨c15, rfl, x15⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h15)
        obtain ⟨c16, rfl, x16⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h16)
        obtain ⟨c17, rfl, x17⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h17)
        obtain ⟨c18, rfl, x18⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h18)
        obtain ⟨c19, rfl, x19⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h19)
        obtain ⟨c20, rfl, x20⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h20)
        obtain ⟨c21, rfl, x21⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h21)
        obtain ⟨c22, rfl, x22⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h22)
        obtain ⟨c23, rfl, x23⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h23)
        obtain ⟨c24, rfl, x24⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h24)
        obtain ⟨c25, rfl, x25⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h25)
        obtain ⟨c26, rfl, x26⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h26)
        obtain ⟨c27, rfl, x27⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h27)
        obtain ⟨c28, rfl, x28⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h28)
        obtain ⟨c29, rfl, x29⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h29)
        obtain ⟨c30, rfl, x30⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h30)
        obtain ⟨c31, rfl, x31⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h31)
        obtain ⟨c32, rfl, x32⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h32)
        clear h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15 h16 h17 h18 h19 h20 h21 h22 h23 h24 h25 h26 h27 h28 h29 h30 h31 h32
        have b1 : c1 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x1; omega
        have b2 : c2 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x2; omega
        have b3 : c3 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x3; omega
        have b4 : c4 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x4; omega
        have b5 : c5 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x5; omega
        have b6 : c6 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x6; omega
        have b7 : c7 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x7; omega
        have b8 : c8 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x8; omega
        have b9 : c9 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x9; omega
        have b10 : c10 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x10; omega
        have b11 : c11 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x11; omega
        have b12 : c12 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x12; omega
        have b13 : c13 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x13; omega
        have b14 : c14 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x14; omega
        have b15 : c15 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x15; omega
        have b16 : c16 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x16; omega
        have b17 : c17 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x17; omega
        have b18 : c18 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x18; omega
        have b19 : c19 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x19; omega
        have b20 : c20 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x20; omega
        have b21 : c21 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x21; omega
        have b22 : c22 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x22; omega
        have b23 : c23 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x23; omega
        have b24 : c24 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x24; omega
        have b25 : c25 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x25; omega
        have b26 : c26 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x26; omega
        have b27 : c27 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x27; omega
        have b28 : c28 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x28; omega
        have b29 : c29 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x29; omega
        have b30 : c30 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x30; omega
        have b31 : c31 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x31; omega
        have b32 : c32 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x32; omega
        simp only [«text_writers_parse_dashed_text:ensures/32»,
          GridCodecProofs.UuidText.segment8, GridCodecProofs.UuidText.bind_ok,
          Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        simp only [«text_put/1», GridCodecProofs.UuidText.idKey, Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
        split
        · rename_i notNil
          exact absurd notNil (GridCodecProofs.UuidText.ofBitsNotAtom _ _)
        simp only [GridCodecProofs.UuidText.tail16OfBits, List.length_append,
          Lynx.Term.Bitstring.integerBits_length, GridCodecProofs.UuidText.isBinaryOfBits,
          GridCodecProofs.UuidText.byteSizeOfBits, Nat.reduceAdd, Nat.reduceDiv, Nat.reduceMod,
          Nat.reduceEqDiff, decide_false, Int.cast_ofNat_Int, Erlang.erlang.«==/2_integers»,
          Lynx.Except.ok_bind, ↓reduceIte]
        simp only [Lynx.Term.true, Lynx.Except.andAlso_true, Lynx.Except.guard_ok]
        simp only [Elixir.GridCodec.Types.UUIDString.«parse_uuid_string!/1»,
          GridCodecProofs.UuidText.extractByte _ b1, GridCodecProofs.UuidText.extractByte _ b2, GridCodecProofs.UuidText.extractByte _ b3, GridCodecProofs.UuidText.extractByte _ b4, GridCodecProofs.UuidText.extractByte _ b5, GridCodecProofs.UuidText.extractByte _ b6, GridCodecProofs.UuidText.extractByte _ b7, GridCodecProofs.UuidText.extractByte _ b8, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b9, GridCodecProofs.UuidText.extractByte _ b10, GridCodecProofs.UuidText.extractByte _ b11, GridCodecProofs.UuidText.extractByte _ b12, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b13, GridCodecProofs.UuidText.extractByte _ b14, GridCodecProofs.UuidText.extractByte _ b15, GridCodecProofs.UuidText.extractByte _ b16, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b17, GridCodecProofs.UuidText.extractByte _ b18, GridCodecProofs.UuidText.extractByte _ b19, GridCodecProofs.UuidText.extractByte _ b20, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b21, GridCodecProofs.UuidText.extractByte _ b22, GridCodecProofs.UuidText.extractByte _ b23, GridCodecProofs.UuidText.extractByte _ b24, GridCodecProofs.UuidText.extractByte _ b25, GridCodecProofs.UuidText.extractByte _ b26, GridCodecProofs.UuidText.extractByte _ b27, GridCodecProofs.UuidText.extractByte _ b28, GridCodecProofs.UuidText.extractByte _ b29, GridCodecProofs.UuidText.extractByte _ b30, GridCodecProofs.UuidText.extractByte _ b31, GridCodecProofs.UuidText.extractLastByte _ b32, GridCodecProofs.UuidText.endOfBits]
        simp only [GridCodecProofs.UuidText.unhexBlock _ x1, GridCodecProofs.UuidText.unhexBlock _ x2, GridCodecProofs.UuidText.unhexBlock _ x3, GridCodecProofs.UuidText.unhexBlock _ x4, GridCodecProofs.UuidText.unhexBlock _ x5, GridCodecProofs.UuidText.unhexBlock _ x6, GridCodecProofs.UuidText.unhexBlock _ x7, GridCodecProofs.UuidText.unhexBlock _ x8, GridCodecProofs.UuidText.unhexBlock _ x9, GridCodecProofs.UuidText.unhexBlock _ x10, GridCodecProofs.UuidText.unhexBlock _ x11, GridCodecProofs.UuidText.unhexBlock _ x12, GridCodecProofs.UuidText.unhexBlock _ x13, GridCodecProofs.UuidText.unhexBlock _ x14, GridCodecProofs.UuidText.unhexBlock _ x15, GridCodecProofs.UuidText.unhexBlock _ x16, GridCodecProofs.UuidText.unhexBlock _ x17, GridCodecProofs.UuidText.unhexBlock _ x18, GridCodecProofs.UuidText.unhexBlock _ x19, GridCodecProofs.UuidText.unhexBlock _ x20, GridCodecProofs.UuidText.unhexBlock _ x21, GridCodecProofs.UuidText.unhexBlock _ x22, GridCodecProofs.UuidText.unhexBlock _ x23, GridCodecProofs.UuidText.unhexBlock _ x24, GridCodecProofs.UuidText.unhexBlock _ x25, GridCodecProofs.UuidText.unhexBlock _ x26, GridCodecProofs.UuidText.unhexBlock _ x27, GridCodecProofs.UuidText.unhexBlock _ x28, GridCodecProofs.UuidText.unhexBlock _ x29, GridCodecProofs.UuidText.unhexBlock _ x30, GridCodecProofs.UuidText.unhexBlock _ x31, GridCodecProofs.UuidText.unhexBlock _ x32,
          GridCodecProofs.UuidText.valueEq _ x1, GridCodecProofs.UuidText.valueEq _ x2, GridCodecProofs.UuidText.valueEq _ x3, GridCodecProofs.UuidText.valueEq _ x4, GridCodecProofs.UuidText.valueEq _ x5, GridCodecProofs.UuidText.valueEq _ x6, GridCodecProofs.UuidText.valueEq _ x7, GridCodecProofs.UuidText.valueEq _ x8, GridCodecProofs.UuidText.valueEq _ x9, GridCodecProofs.UuidText.valueEq _ x10, GridCodecProofs.UuidText.valueEq _ x11, GridCodecProofs.UuidText.valueEq _ x12, GridCodecProofs.UuidText.valueEq _ x13, GridCodecProofs.UuidText.valueEq _ x14, GridCodecProofs.UuidText.valueEq _ x15, GridCodecProofs.UuidText.valueEq _ x16, GridCodecProofs.UuidText.valueEq _ x17, GridCodecProofs.UuidText.valueEq _ x18, GridCodecProofs.UuidText.valueEq _ x19, GridCodecProofs.UuidText.valueEq _ x20, GridCodecProofs.UuidText.valueEq _ x21, GridCodecProofs.UuidText.valueEq _ x22, GridCodecProofs.UuidText.valueEq _ x23, GridCodecProofs.UuidText.valueEq _ x24, GridCodecProofs.UuidText.valueEq _ x25, GridCodecProofs.UuidText.valueEq _ x26, GridCodecProofs.UuidText.valueEq _ x27, GridCodecProofs.UuidText.valueEq _ x28, GridCodecProofs.UuidText.valueEq _ x29, GridCodecProofs.UuidText.valueEq _ x30, GridCodecProofs.UuidText.valueEq _ x31, GridCodecProofs.UuidText.valueEq _ x32,
          GridCodecProofs.UuidText.segment4, GridCodecProofs.UuidText.bind_ok, Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        simp only [GridCodecProofs.UuidText.segment16OfBits, List.length_append,
          Lynx.Term.Bitstring.integerBits_length, Nat.reduceAdd, Lynx.Except.ok_bind]
        exact Erlang.erlang.«=:=/2_self» _
        """

    law text_writers_parse_undashed_text(
          c1,
          c2,
          c3,
          c4,
          c5,
          c6,
          c7,
          c8,
          c9,
          c10,
          c11,
          c12,
          c13,
          c14,
          c15,
          c16,
          c17,
          c18,
          c19,
          c20,
          c21,
          c22,
          c23,
          c24,
          c25,
          c26,
          c27,
          c28,
          c29,
          c30,
          c31,
          c32
        ),
        requires:
          hex?(c1) and hex?(c2) and hex?(c3) and hex?(c4) and hex?(c5) and hex?(c6) and hex?(c7) and
            hex?(c8) and hex?(c9) and hex?(c10) and hex?(c11) and hex?(c12) and hex?(c13) and
            hex?(c14) and hex?(c15) and hex?(c16) and hex?(c17) and hex?(c18) and hex?(c19) and
            hex?(c20) and hex?(c21) and hex?(c22) and hex?(c23) and hex?(c24) and hex?(c25) and
            hex?(c26) and hex?(c27) and hex?(c28) and hex?(c29) and hex?(c30) and hex?(c31) and
            hex?(c32),
        expects:
          text_put(%{
            id:
              <<c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15, c16, c17, c18,
                c19, c20, c21, c22, c23, c24, c25, c26, c27, c28, c29, c30, c31, c32>>
          }) ===
            <<value(c1)::4, value(c2)::4, value(c3)::4, value(c4)::4, value(c5)::4, value(c6)::4,
              value(c7)::4, value(c8)::4, value(c9)::4, value(c10)::4, value(c11)::4,
              value(c12)::4, value(c13)::4, value(c14)::4, value(c15)::4, value(c16)::4,
              value(c17)::4, value(c18)::4, value(c19)::4, value(c20)::4, value(c21)::4,
              value(c22)::4, value(c23)::4, value(c24)::4, value(c25)::4, value(c26)::4,
              value(c27)::4, value(c28)::4, value(c29)::4, value(c30)::4, value(c31)::4,
              value(c32)::4>>,
        proof: ~LEAN"""
        simp only [«text_writers_parse_undashed_text:requires/32»,
          Lynx.Term.true, Lynx.Except.andAlso_eq_true] at requires
        obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩, h12⟩, h13⟩, h14⟩, h15⟩, h16⟩, h17⟩, h18⟩, h19⟩, h20⟩, h21⟩, h22⟩, h23⟩, h24⟩, h25⟩, h26⟩, h27⟩, h28⟩, h29⟩, h30⟩, h31⟩, h32⟩ := requires
        obtain ⟨c1, rfl, x1⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h1)
        obtain ⟨c2, rfl, x2⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h2)
        obtain ⟨c3, rfl, x3⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h3)
        obtain ⟨c4, rfl, x4⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h4)
        obtain ⟨c5, rfl, x5⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h5)
        obtain ⟨c6, rfl, x6⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h6)
        obtain ⟨c7, rfl, x7⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h7)
        obtain ⟨c8, rfl, x8⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h8)
        obtain ⟨c9, rfl, x9⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h9)
        obtain ⟨c10, rfl, x10⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h10)
        obtain ⟨c11, rfl, x11⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h11)
        obtain ⟨c12, rfl, x12⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h12)
        obtain ⟨c13, rfl, x13⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h13)
        obtain ⟨c14, rfl, x14⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h14)
        obtain ⟨c15, rfl, x15⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h15)
        obtain ⟨c16, rfl, x16⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h16)
        obtain ⟨c17, rfl, x17⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h17)
        obtain ⟨c18, rfl, x18⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h18)
        obtain ⟨c19, rfl, x19⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h19)
        obtain ⟨c20, rfl, x20⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h20)
        obtain ⟨c21, rfl, x21⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h21)
        obtain ⟨c22, rfl, x22⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h22)
        obtain ⟨c23, rfl, x23⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h23)
        obtain ⟨c24, rfl, x24⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h24)
        obtain ⟨c25, rfl, x25⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h25)
        obtain ⟨c26, rfl, x26⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h26)
        obtain ⟨c27, rfl, x27⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h27)
        obtain ⟨c28, rfl, x28⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h28)
        obtain ⟨c29, rfl, x29⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h29)
        obtain ⟨c30, rfl, x30⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h30)
        obtain ⟨c31, rfl, x31⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h31)
        obtain ⟨c32, rfl, x32⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h32)
        clear h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15 h16 h17 h18 h19 h20 h21 h22 h23 h24 h25 h26 h27 h28 h29 h30 h31 h32
        have b1 : c1 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x1; omega
        have b2 : c2 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x2; omega
        have b3 : c3 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x3; omega
        have b4 : c4 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x4; omega
        have b5 : c5 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x5; omega
        have b6 : c6 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x6; omega
        have b7 : c7 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x7; omega
        have b8 : c8 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x8; omega
        have b9 : c9 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x9; omega
        have b10 : c10 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x10; omega
        have b11 : c11 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x11; omega
        have b12 : c12 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x12; omega
        have b13 : c13 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x13; omega
        have b14 : c14 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x14; omega
        have b15 : c15 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x15; omega
        have b16 : c16 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x16; omega
        have b17 : c17 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x17; omega
        have b18 : c18 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x18; omega
        have b19 : c19 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x19; omega
        have b20 : c20 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x20; omega
        have b21 : c21 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x21; omega
        have b22 : c22 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x22; omega
        have b23 : c23 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x23; omega
        have b24 : c24 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x24; omega
        have b25 : c25 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x25; omega
        have b26 : c26 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x26; omega
        have b27 : c27 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x27; omega
        have b28 : c28 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x28; omega
        have b29 : c29 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x29; omega
        have b30 : c30 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x30; omega
        have b31 : c31 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x31; omega
        have b32 : c32 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x32; omega
        simp only [«text_writers_parse_undashed_text:ensures/32»,
          GridCodecProofs.UuidText.segment8, GridCodecProofs.UuidText.bind_ok,
          Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        simp only [«text_put/1», GridCodecProofs.UuidText.idKey, Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
        split
        · rename_i notNil
          exact absurd notNil (GridCodecProofs.UuidText.ofBitsNotAtom _ _)
        simp only [↓GridCodecProofs.UuidText.skipDashed, ↓GridCodecProofs.UuidText.takeUndashed,
          GridCodecProofs.UuidText.tail16OfBits, List.length_append,
          Lynx.Term.Bitstring.integerBits_length, GridCodecProofs.UuidText.isBinaryOfBits,
          GridCodecProofs.UuidText.byteSizeOfBits, Nat.reduceAdd, Nat.reduceDiv, Nat.reduceMod,
          Nat.reduceEqDiff, decide_false, Int.cast_ofNat_Int, Erlang.erlang.«==/2_integers»,
          Lynx.Except.ok_bind, ↓reduceIte]
        simp only [Elixir.GridCodec.Types.UUIDString.«parse_uuid_nodash!/1»,
          GridCodecProofs.UuidText.extractByte _ b1, GridCodecProofs.UuidText.extractByte _ b2, GridCodecProofs.UuidText.extractByte _ b3, GridCodecProofs.UuidText.extractByte _ b4, GridCodecProofs.UuidText.extractByte _ b5, GridCodecProofs.UuidText.extractByte _ b6, GridCodecProofs.UuidText.extractByte _ b7, GridCodecProofs.UuidText.extractByte _ b8, GridCodecProofs.UuidText.extractByte _ b9, GridCodecProofs.UuidText.extractByte _ b10, GridCodecProofs.UuidText.extractByte _ b11, GridCodecProofs.UuidText.extractByte _ b12, GridCodecProofs.UuidText.extractByte _ b13, GridCodecProofs.UuidText.extractByte _ b14, GridCodecProofs.UuidText.extractByte _ b15, GridCodecProofs.UuidText.extractByte _ b16, GridCodecProofs.UuidText.extractByte _ b17, GridCodecProofs.UuidText.extractByte _ b18, GridCodecProofs.UuidText.extractByte _ b19, GridCodecProofs.UuidText.extractByte _ b20, GridCodecProofs.UuidText.extractByte _ b21, GridCodecProofs.UuidText.extractByte _ b22, GridCodecProofs.UuidText.extractByte _ b23, GridCodecProofs.UuidText.extractByte _ b24, GridCodecProofs.UuidText.extractByte _ b25, GridCodecProofs.UuidText.extractByte _ b26, GridCodecProofs.UuidText.extractByte _ b27, GridCodecProofs.UuidText.extractByte _ b28, GridCodecProofs.UuidText.extractByte _ b29, GridCodecProofs.UuidText.extractByte _ b30, GridCodecProofs.UuidText.extractByte _ b31, GridCodecProofs.UuidText.extractLastByte _ b32, GridCodecProofs.UuidText.endOfBits]
        simp only [GridCodecProofs.UuidText.unhexBlock _ x1, GridCodecProofs.UuidText.unhexBlock _ x2, GridCodecProofs.UuidText.unhexBlock _ x3, GridCodecProofs.UuidText.unhexBlock _ x4, GridCodecProofs.UuidText.unhexBlock _ x5, GridCodecProofs.UuidText.unhexBlock _ x6, GridCodecProofs.UuidText.unhexBlock _ x7, GridCodecProofs.UuidText.unhexBlock _ x8, GridCodecProofs.UuidText.unhexBlock _ x9, GridCodecProofs.UuidText.unhexBlock _ x10, GridCodecProofs.UuidText.unhexBlock _ x11, GridCodecProofs.UuidText.unhexBlock _ x12, GridCodecProofs.UuidText.unhexBlock _ x13, GridCodecProofs.UuidText.unhexBlock _ x14, GridCodecProofs.UuidText.unhexBlock _ x15, GridCodecProofs.UuidText.unhexBlock _ x16, GridCodecProofs.UuidText.unhexBlock _ x17, GridCodecProofs.UuidText.unhexBlock _ x18, GridCodecProofs.UuidText.unhexBlock _ x19, GridCodecProofs.UuidText.unhexBlock _ x20, GridCodecProofs.UuidText.unhexBlock _ x21, GridCodecProofs.UuidText.unhexBlock _ x22, GridCodecProofs.UuidText.unhexBlock _ x23, GridCodecProofs.UuidText.unhexBlock _ x24, GridCodecProofs.UuidText.unhexBlock _ x25, GridCodecProofs.UuidText.unhexBlock _ x26, GridCodecProofs.UuidText.unhexBlock _ x27, GridCodecProofs.UuidText.unhexBlock _ x28, GridCodecProofs.UuidText.unhexBlock _ x29, GridCodecProofs.UuidText.unhexBlock _ x30, GridCodecProofs.UuidText.unhexBlock _ x31, GridCodecProofs.UuidText.unhexBlock _ x32,
          GridCodecProofs.UuidText.valueEq _ x1, GridCodecProofs.UuidText.valueEq _ x2, GridCodecProofs.UuidText.valueEq _ x3, GridCodecProofs.UuidText.valueEq _ x4, GridCodecProofs.UuidText.valueEq _ x5, GridCodecProofs.UuidText.valueEq _ x6, GridCodecProofs.UuidText.valueEq _ x7, GridCodecProofs.UuidText.valueEq _ x8, GridCodecProofs.UuidText.valueEq _ x9, GridCodecProofs.UuidText.valueEq _ x10, GridCodecProofs.UuidText.valueEq _ x11, GridCodecProofs.UuidText.valueEq _ x12, GridCodecProofs.UuidText.valueEq _ x13, GridCodecProofs.UuidText.valueEq _ x14, GridCodecProofs.UuidText.valueEq _ x15, GridCodecProofs.UuidText.valueEq _ x16, GridCodecProofs.UuidText.valueEq _ x17, GridCodecProofs.UuidText.valueEq _ x18, GridCodecProofs.UuidText.valueEq _ x19, GridCodecProofs.UuidText.valueEq _ x20, GridCodecProofs.UuidText.valueEq _ x21, GridCodecProofs.UuidText.valueEq _ x22, GridCodecProofs.UuidText.valueEq _ x23, GridCodecProofs.UuidText.valueEq _ x24, GridCodecProofs.UuidText.valueEq _ x25, GridCodecProofs.UuidText.valueEq _ x26, GridCodecProofs.UuidText.valueEq _ x27, GridCodecProofs.UuidText.valueEq _ x28, GridCodecProofs.UuidText.valueEq _ x29, GridCodecProofs.UuidText.valueEq _ x30, GridCodecProofs.UuidText.valueEq _ x31, GridCodecProofs.UuidText.valueEq _ x32,
          GridCodecProofs.UuidText.segment4, GridCodecProofs.UuidText.bind_ok, Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        simp only [GridCodecProofs.UuidText.segment16OfBits, List.length_append,
          Lynx.Term.Bitstring.integerBits_length, Nat.reduceAdd, Lynx.Except.ok_bind]
        exact Erlang.erlang.«=:=/2_self» _
        """

    law raw_decoders_return_the_field_or_nil(field),
      requires: uuid?(field),
      expects: raw_decode(field) === if(field == <<0::128>>, do: nil, else: field),
      proof: ~LEAN"""
      obtain ⟨bytes, size, rfl⟩ := GridCodecProofs.UuidText.uuidOf field requires
      obtain ⟨p, equal⟩ := GridCodecProofs.UuidText.equalBool (GridCodecProofs.wireBytes bytes)
        (.bitstring ⟨#[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩ 0 (Lynx.Term.Bitstring.valid_aligned _))
      cases p <;>
        simp [«raw_decoders_return_the_field_or_nil:ensures/1», «raw_decode/1», equal, Lynx.Term.true,
          Lynx.Term.false, Erlang.erlang.«=:=/2_self»]
      """

    law text_decoders_format_the_field_or_return_nil(field),
      requires: uuid?(field),
      expects:
        text_decode(field) ===
          if(field == <<0::128>>, do: nil, else: UUIDString.format_uuid(field)),
      proof: ~LEAN"""
      obtain ⟨bytes, size, rfl⟩ := GridCodecProofs.UuidText.uuidOf field requires
      obtain ⟨p, equal⟩ := GridCodecProofs.UuidText.equalBool (GridCodecProofs.wireBytes bytes)
        (.bitstring ⟨#[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩ 0 (Lynx.Term.Bitstring.valid_aligned _))
      obtain ⟨text, formatted⟩ := GridCodecProofs.UuidText.formatTotal bytes size
      cases p <;>
        simp [«text_decoders_format_the_field_or_return_nil:ensures/1», «text_decode/1», equal, formatted,
          Lynx.Term.true, Lynx.Term.false, Erlang.erlang.«=:=/2_self»]
      """

    law prefixed_getters_return_nil_only_for_the_null_sentinel(input, offset),
      requires: complete_prefixed?(input, offset),
      expects: prefixed_get(input, offset) === prefixed_reference(input, offset),
      proof: ~LEAN"""
      obtain ⟨bytes, index, rfl, rfl, fits⟩ :=
        GridCodecProofs.UuidText.completePrefixed input offset requires
      obtain ⟨value, reference⟩ := GridCodecProofs.UuidText.prefixedReference bytes index fits
      simp [«prefixed_getters_return_nil_only_for_the_null_sentinel:ensures/2»,
        GridCodecProofs.UuidText.prefixedGet bytes index fits, reference, Erlang.erlang.«=:=/2_self»]
      """

    law prefixed_decoders_ignore_the_tag_outside_the_null_sentinel(field),
      requires: prefixed?(field),
      expects:
        prefixed_decode(field) ===
          if(field == <<0, 0::128>>,
            do: nil,
            else: "user-" <> UUIDString.format_uuid(binary_part(field, 1, 16))
          ),
      proof: ~LEAN"""
      obtain ⟨bytes, size, rfl⟩ := GridCodecProofs.UuidText.prefixedOf field requires
      by_cases null : bytes = List.replicate 17 0
      · subst null
        rfl
      obtain ⟨b, rest, rfl⟩ : ∃ b rest, bytes = b :: rest := by
        cases bytes with
        | nil => simp at size
        | cons b rest => exact ⟨b, rest, rfl⟩
      have restSize : rest.length = 16 := by simpa using size
      obtain ⟨value, text⟩ := GridCodecProofs.UuidText.userTextOk rest restSize
      have unfolded := text
      simp only [GridCodecProofs.UuidText.userText] at unfolded
      have part : Erlang.erlang.«binary_part/3» (GridCodecProofs.wireBytes (b :: rest)) (.integer 1)
          (.integer 16) = .ok (GridCodecProofs.wireBytes rest) := by
        have sliced := GridCodecProofs.binaryPart_wireBytes (b :: rest) 1 16 (by simp [restSize])
        rw [show ((b :: rest).drop 1).take 16 = rest from List.take_of_length_le (by simp [restSize])]
          at sliced
        simpa using sliced
      have zero : (Lynx.Term.bitstring ⟨#[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩ 0
          (Lynx.Term.Bitstring.valid_aligned _) : Lynx.Term) =
            GridCodecProofs.wireBytes (List.replicate 17 0) := rfl
      simp only [«prefixed_decoders_ignore_the_tag_outside_the_null_sentinel:ensures/1»,
        GridCodecProofs.UuidText.prefixedDecode b rest restSize null, zero,
        GridCodecProofs.UuidText.wireEq, if_neg null, Lynx.Term.false, part, text, unfolded,
        Lynx.Except.ok_bind]
      exact Erlang.erlang.«=:=/2_self» _
      """

    law prefixed_writers_tag_the_parsed_uuid(
          p1,
          p2,
          p3,
          p4,
          p5,
          c1,
          c2,
          c3,
          c4,
          c5,
          c6,
          c7,
          c8,
          c9,
          c10,
          c11,
          c12,
          c13,
          c14,
          c15,
          c16,
          c17,
          c18,
          c19,
          c20,
          c21,
          c22,
          c23,
          c24,
          c25,
          c26,
          c27,
          c28,
          c29,
          c30,
          c31,
          c32
        ),
        requires:
          byte?(p1) and byte?(p2) and byte?(p3) and byte?(p4) and byte?(p5) and hex?(c1) and
            hex?(c2) and hex?(c3) and hex?(c4) and hex?(c5) and hex?(c6) and hex?(c7) and hex?(c8) and
            hex?(c9) and hex?(c10) and hex?(c11) and hex?(c12) and hex?(c13) and hex?(c14) and
            hex?(c15) and hex?(c16) and hex?(c17) and hex?(c18) and hex?(c19) and hex?(c20) and
            hex?(c21) and hex?(c22) and hex?(c23) and hex?(c24) and hex?(c25) and hex?(c26) and
            hex?(c27) and hex?(c28) and hex?(c29) and hex?(c30) and hex?(c31) and hex?(c32),
        expects:
          prefixed_put(%{
            id:
              <<p1, p2, p3, p4, p5, c1, c2, c3, c4, c5, c6, c7, c8, ?-, c9, c10, c11, c12, ?-,
                c13, c14, c15, c16, ?-, c17, c18, c19, c20, ?-, c21, c22, c23, c24, c25, c26, c27,
                c28, c29, c30, c31, c32>>
          }) ===
            <<0xA5, value(c1)::4, value(c2)::4, value(c3)::4, value(c4)::4, value(c5)::4,
              value(c6)::4, value(c7)::4, value(c8)::4, value(c9)::4, value(c10)::4,
              value(c11)::4, value(c12)::4, value(c13)::4, value(c14)::4, value(c15)::4,
              value(c16)::4, value(c17)::4, value(c18)::4, value(c19)::4, value(c20)::4,
              value(c21)::4, value(c22)::4, value(c23)::4, value(c24)::4, value(c25)::4,
              value(c26)::4, value(c27)::4, value(c28)::4, value(c29)::4, value(c30)::4,
              value(c31)::4, value(c32)::4>> and
            prefixed_put(%{id: nil}) === <<0, 0::128>>,
        proof: ~LEAN"""
        simp only [«prefixed_writers_tag_the_parsed_uuid:requires/37»,
          Lynx.Term.true, Lynx.Except.andAlso_eq_true] at requires
        obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨hp1, hp2⟩, hp3⟩, hp4⟩, hp5⟩, h1⟩, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩, h12⟩, h13⟩, h14⟩, h15⟩, h16⟩, h17⟩, h18⟩, h19⟩, h20⟩, h21⟩, h22⟩, h23⟩, h24⟩, h25⟩, h26⟩, h27⟩, h28⟩, h29⟩, h30⟩, h31⟩, h32⟩ := requires
        obtain ⟨q1, rfl⟩ := GridCodecProofs.UuidText.byteOf _ (by simpa [Lynx.Term.true] using hp1)
        obtain ⟨q2, rfl⟩ := GridCodecProofs.UuidText.byteOf _ (by simpa [Lynx.Term.true] using hp2)
        obtain ⟨q3, rfl⟩ := GridCodecProofs.UuidText.byteOf _ (by simpa [Lynx.Term.true] using hp3)
        obtain ⟨q4, rfl⟩ := GridCodecProofs.UuidText.byteOf _ (by simpa [Lynx.Term.true] using hp4)
        obtain ⟨q5, rfl⟩ := GridCodecProofs.UuidText.byteOf _ (by simpa [Lynx.Term.true] using hp5)
        obtain ⟨c1, rfl, x1⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h1)
        obtain ⟨c2, rfl, x2⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h2)
        obtain ⟨c3, rfl, x3⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h3)
        obtain ⟨c4, rfl, x4⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h4)
        obtain ⟨c5, rfl, x5⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h5)
        obtain ⟨c6, rfl, x6⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h6)
        obtain ⟨c7, rfl, x7⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h7)
        obtain ⟨c8, rfl, x8⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h8)
        obtain ⟨c9, rfl, x9⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h9)
        obtain ⟨c10, rfl, x10⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h10)
        obtain ⟨c11, rfl, x11⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h11)
        obtain ⟨c12, rfl, x12⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h12)
        obtain ⟨c13, rfl, x13⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h13)
        obtain ⟨c14, rfl, x14⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h14)
        obtain ⟨c15, rfl, x15⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h15)
        obtain ⟨c16, rfl, x16⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h16)
        obtain ⟨c17, rfl, x17⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h17)
        obtain ⟨c18, rfl, x18⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h18)
        obtain ⟨c19, rfl, x19⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h19)
        obtain ⟨c20, rfl, x20⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h20)
        obtain ⟨c21, rfl, x21⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h21)
        obtain ⟨c22, rfl, x22⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h22)
        obtain ⟨c23, rfl, x23⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h23)
        obtain ⟨c24, rfl, x24⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h24)
        obtain ⟨c25, rfl, x25⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h25)
        obtain ⟨c26, rfl, x26⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h26)
        obtain ⟨c27, rfl, x27⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h27)
        obtain ⟨c28, rfl, x28⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h28)
        obtain ⟨c29, rfl, x29⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h29)
        obtain ⟨c30, rfl, x30⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h30)
        obtain ⟨c31, rfl, x31⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h31)
        obtain ⟨c32, rfl, x32⟩ := GridCodecProofs.UuidText.hexOf _ (by simpa [Lynx.Term.true] using h32)
        have b1 : c1 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x1; omega
        have b2 : c2 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x2; omega
        have b3 : c3 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x3; omega
        have b4 : c4 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x4; omega
        have b5 : c5 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x5; omega
        have b6 : c6 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x6; omega
        have b7 : c7 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x7; omega
        have b8 : c8 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x8; omega
        have b9 : c9 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x9; omega
        have b10 : c10 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x10; omega
        have b11 : c11 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x11; omega
        have b12 : c12 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x12; omega
        have b13 : c13 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x13; omega
        have b14 : c14 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x14; omega
        have b15 : c15 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x15; omega
        have b16 : c16 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x16; omega
        have b17 : c17 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x17; omega
        have b18 : c18 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x18; omega
        have b19 : c19 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x19; omega
        have b20 : c20 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x20; omega
        have b21 : c21 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x21; omega
        have b22 : c22 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x22; omega
        have b23 : c23 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x23; omega
        have b24 : c24 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x24; omega
        have b25 : c25 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x25; omega
        have b26 : c26 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x26; omega
        have b27 : c27 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x27; omega
        have b28 : c28 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x28; omega
        have b29 : c29 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x29; omega
        have b30 : c30 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x30; omega
        have b31 : c31 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x31; omega
        have b32 : c32 < 256 := by unfold GridCodecProofs.UuidText.IsHex at x32; omega
        clear hp1 hp2 hp3 hp4 hp5 h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15 h16 h17 h18 h19 h20 h21 h22 h23 h24 h25 h26 h27 h28 h29 h30 h31 h32
        simp only [«prefixed_writers_tag_the_parsed_uuid:ensures/37»,
          GridCodecProofs.UuidText.segment8, GridCodecProofs.UuidText.bind_ok,
          Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        simp only [«prefixed_put/1», GridCodecProofs.UuidText.idKey, Lynx.Except.ok_bind, Lynx.Except.pure_eq_ok]
        split
        · rename_i notNil
          exact absurd notNil (GridCodecProofs.UuidText.ofBitsNotAtom _ _)
        simp only [GridCodecProofs.UuidText.dropPrefix5, Lynx.Term.Bitstring.extract_some, GridCodecProofs.UuidText.tail36OfBits,
          List.length_append, Lynx.Term.Bitstring.integerBits_length, Nat.reduceAdd, decide_true]
        simp only [Elixir.GridCodec.Types.UUIDString.«parse_uuid_string!/1»,
          GridCodecProofs.UuidText.extractByte _ b1, GridCodecProofs.UuidText.extractByte _ b2, GridCodecProofs.UuidText.extractByte _ b3, GridCodecProofs.UuidText.extractByte _ b4, GridCodecProofs.UuidText.extractByte _ b5, GridCodecProofs.UuidText.extractByte _ b6, GridCodecProofs.UuidText.extractByte _ b7, GridCodecProofs.UuidText.extractByte _ b8, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b9, GridCodecProofs.UuidText.extractByte _ b10, GridCodecProofs.UuidText.extractByte _ b11, GridCodecProofs.UuidText.extractByte _ b12, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b13, GridCodecProofs.UuidText.extractByte _ b14, GridCodecProofs.UuidText.extractByte _ b15, GridCodecProofs.UuidText.extractByte _ b16, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b17, GridCodecProofs.UuidText.extractByte _ b18, GridCodecProofs.UuidText.extractByte _ b19, GridCodecProofs.UuidText.extractByte _ b20, GridCodecProofs.UuidText.extractDash, GridCodecProofs.UuidText.extractByte _ b21, GridCodecProofs.UuidText.extractByte _ b22, GridCodecProofs.UuidText.extractByte _ b23, GridCodecProofs.UuidText.extractByte _ b24, GridCodecProofs.UuidText.extractByte _ b25, GridCodecProofs.UuidText.extractByte _ b26, GridCodecProofs.UuidText.extractByte _ b27, GridCodecProofs.UuidText.extractByte _ b28, GridCodecProofs.UuidText.extractByte _ b29, GridCodecProofs.UuidText.extractByte _ b30, GridCodecProofs.UuidText.extractByte _ b31, GridCodecProofs.UuidText.extractLastByte _ b32, GridCodecProofs.UuidText.endOfBits]
        simp only [GridCodecProofs.UuidText.unhexBlock _ x1, GridCodecProofs.UuidText.unhexBlock _ x2, GridCodecProofs.UuidText.unhexBlock _ x3, GridCodecProofs.UuidText.unhexBlock _ x4, GridCodecProofs.UuidText.unhexBlock _ x5, GridCodecProofs.UuidText.unhexBlock _ x6, GridCodecProofs.UuidText.unhexBlock _ x7, GridCodecProofs.UuidText.unhexBlock _ x8, GridCodecProofs.UuidText.unhexBlock _ x9, GridCodecProofs.UuidText.unhexBlock _ x10, GridCodecProofs.UuidText.unhexBlock _ x11, GridCodecProofs.UuidText.unhexBlock _ x12, GridCodecProofs.UuidText.unhexBlock _ x13, GridCodecProofs.UuidText.unhexBlock _ x14, GridCodecProofs.UuidText.unhexBlock _ x15, GridCodecProofs.UuidText.unhexBlock _ x16, GridCodecProofs.UuidText.unhexBlock _ x17, GridCodecProofs.UuidText.unhexBlock _ x18, GridCodecProofs.UuidText.unhexBlock _ x19, GridCodecProofs.UuidText.unhexBlock _ x20, GridCodecProofs.UuidText.unhexBlock _ x21, GridCodecProofs.UuidText.unhexBlock _ x22, GridCodecProofs.UuidText.unhexBlock _ x23, GridCodecProofs.UuidText.unhexBlock _ x24, GridCodecProofs.UuidText.unhexBlock _ x25, GridCodecProofs.UuidText.unhexBlock _ x26, GridCodecProofs.UuidText.unhexBlock _ x27, GridCodecProofs.UuidText.unhexBlock _ x28, GridCodecProofs.UuidText.unhexBlock _ x29, GridCodecProofs.UuidText.unhexBlock _ x30, GridCodecProofs.UuidText.unhexBlock _ x31, GridCodecProofs.UuidText.unhexBlock _ x32,
          GridCodecProofs.UuidText.valueEq _ x1, GridCodecProofs.UuidText.valueEq _ x2, GridCodecProofs.UuidText.valueEq _ x3, GridCodecProofs.UuidText.valueEq _ x4, GridCodecProofs.UuidText.valueEq _ x5, GridCodecProofs.UuidText.valueEq _ x6, GridCodecProofs.UuidText.valueEq _ x7, GridCodecProofs.UuidText.valueEq _ x8, GridCodecProofs.UuidText.valueEq _ x9, GridCodecProofs.UuidText.valueEq _ x10, GridCodecProofs.UuidText.valueEq _ x11, GridCodecProofs.UuidText.valueEq _ x12, GridCodecProofs.UuidText.valueEq _ x13, GridCodecProofs.UuidText.valueEq _ x14, GridCodecProofs.UuidText.valueEq _ x15, GridCodecProofs.UuidText.valueEq _ x16, GridCodecProofs.UuidText.valueEq _ x17, GridCodecProofs.UuidText.valueEq _ x18, GridCodecProofs.UuidText.valueEq _ x19, GridCodecProofs.UuidText.valueEq _ x20, GridCodecProofs.UuidText.valueEq _ x21, GridCodecProofs.UuidText.valueEq _ x22, GridCodecProofs.UuidText.valueEq _ x23, GridCodecProofs.UuidText.valueEq _ x24, GridCodecProofs.UuidText.valueEq _ x25, GridCodecProofs.UuidText.valueEq _ x26, GridCodecProofs.UuidText.valueEq _ x27, GridCodecProofs.UuidText.valueEq _ x28, GridCodecProofs.UuidText.valueEq _ x29, GridCodecProofs.UuidText.valueEq _ x30, GridCodecProofs.UuidText.valueEq _ x31, GridCodecProofs.UuidText.valueEq _ x32,
          GridCodecProofs.UuidText.segment4, GridCodecProofs.UuidText.bind_ok, Lynx.Term.Bitstring.append_bits, Lynx.Except.ok_bind]
        simp only [GridCodecProofs.UuidText.segment16OfBits, GridCodecProofs.UuidText.segment8,
          GridCodecProofs.UuidText.bind_ok, Lynx.Term.Bitstring.append_bits, List.length_append,
          Lynx.Term.Bitstring.integerBits_length, Nat.reduceAdd, Lynx.Except.ok_bind]
        simp only [GridCodecProofs.UuidText.segment17OfBits, List.length_append,
          Lynx.Term.Bitstring.integerBits_length, Nat.reduceAdd, Lynx.Except.ok_bind]
        rw [Erlang.erlang.«=:=/2_self»]
        rfl
        """
  end
end
