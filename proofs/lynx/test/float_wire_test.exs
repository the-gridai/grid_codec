defmodule GridCodec.Lynx.FloatWireTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.F32
  alias GridCodec.Types.F64

  data = Macro.var(:data, __MODULE__)
  field = Macro.var(:field, __MODULE__)
  input = Macro.var(:input, __MODULE__)
  offset = Macro.var(:offset, __MODULE__)
  pinned = {:^, [], [offset]}

  # The field writers, value decoders and getters compiled into codecs, with
  # the default (null) value codecs pass for a missing field.
  for {mod, width, endian} <- [
        {F64, 64, :little},
        {F64, 64, :big},
        {F32, 32, :little},
        {F32, 32, :big}
      ] do
    suffix = :"#{width}_#{endian}"
    writer = mod.encode_ast(:x, mod.null_value(), endian, data)
    pattern = mod.decode_pattern_ast(field, endian)
    value = mod.decode_value_ast(field)
    getter = mod.getter_ast(pinned, endian, input)

    def unquote(:"put_#{suffix}")(unquote(data)), do: <<unquote(writer)>>
    def unquote(:"decode_#{suffix}")(<<unquote(pattern)>>), do: unquote(value)
    def unquote(:"get_#{suffix}")(unquote(input), unquote(offset)), do: unquote(getter)
  end

  def complete?(input, offset, size) do
    is_binary(input) and is_integer(offset) and offset >= 0 and offset + size <= byte_size(input)
  end

  # The word at `offset`, read as an unsigned integer in each byte order.
  def word_64_little(input, offset) do
    <<_::binary-size(^offset), word::unsigned-little-64, _::binary>> = input
    word
  end

  def word_64_big(input, offset) do
    <<_::binary-size(^offset), word::unsigned-big-64, _::binary>> = input
    word
  end

  def word_32_little(input, offset) do
    <<_::binary-size(^offset), word::unsigned-little-32, _::binary>> = input
    word
  end

  def word_32_big(input, offset) do
    <<_::binary-size(^offset), word::unsigned-big-32, _::binary>> = input
    word
  end

  # A binary64 word read back as a float re-encodes to exactly that word.
  def reencodes_64?(nil, _word), do: true
  def reencodes_64?(float, word), do: is_float(float) and <<float::float-64>> === <<word::64>>

  def word?(word, limit), do: is_integer(word) and word >= 0 and word < limit

  test "the float wire paths agree with the references on the BEAM" do
    for v <- [1.5, -2.25, 0.0, -0.0, 1.0e300] do
      assert put_64_little(%{x: v}) == <<v::float-little-64>>
      assert put_32_big(%{x: v}) == <<v::float-big-32>>
    end

    assert put_64_big(%{}) == <<0x7FF8000000000000::64>>
    assert put_32_little(%{x: nil}) == <<0x7FC00000::little-32>>

    for word <- [
          0,
          0x3FF8000000000000,
          0x7FF0000000000000,
          0x7FF8000000000001,
          0x8000000000000000
        ] do
      assert reencodes_64?(F64.from_bits(word), word)
      assert F64.from_bits(word) == nil == (rem(div(word, 4_503_599_627_370_496), 2048) == 2047)
    end

    input = <<9, 0x3FF8000000000000::little-64, 7>>
    assert get_64_little(input, 1) == F64.from_bits(word_64_little(input, 1))
    assert F32.get_value(<<9, 1.5::float-big-32>>, 1, :big) == 1.5
  end

  laws "IEEE float wire paths", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("float_wire_lean")

    law f64_writers_emit_the_float_or_the_null_sentinel(v),
      requires: is_float(v),
      expects:
        put_64_little(%{x: v}) === <<v::float-little-64>> and
          put_64_big(%{x: v}) === <<v::float-big-64>> and
          put_64_little(%{x: nil}) === <<0x7FF8000000000000::little-64>> and
          put_64_little(%{x: :nan}) === <<0x7FF8000000000000::little-64>> and
          put_64_little(%{}) === <<0x7FF8000000000000::little-64>> and
          put_64_big(%{x: nil}) === <<0x7FF8000000000000::big-64>> and
          put_64_big(%{x: :nan}) === <<0x7FF8000000000000::big-64>> and
          put_64_big(%{}) === <<0x7FF8000000000000::big-64>>,
      proof: ~LEAN"""
      cases v <;> simp [«f64_writers_emit_the_float_or_the_null_sentinel:requires/1»,
        Erlang.erlang.«is_float/1», Lynx.Term.true, Lynx.Term.false] at requires
      rename_i v
      obtain ⟨l, ls, hl⟩ := GridCodecProofs.FloatWire.float64Ok v Bool.true
      obtain ⟨b, bs, hb⟩ := GridCodecProofs.FloatWire.float64Ok v Bool.false
      simp [«f64_writers_emit_the_float_or_the_null_sentinel:ensures/1», «put_64_little/1»,
        «put_64_big/1», GridCodecProofs.FloatWire.lookupX, GridCodecProofs.FloatWire.lookupEmpty,
        hl, hb, GridCodecProofs.FloatWire.bits8 l ls, GridCodecProofs.FloatWire.bits8 b bs,
        GridCodecProofs.FloatWire.bytes8 ⟨#[0, 0, 0, 0, 0, 0, 248, 127]⟩ rfl,
        GridCodecProofs.FloatWire.bytes8 ⟨#[127, 248, 0, 0, 0, 0, 0, 0]⟩ rfl,
        Erlang.erlang.«=:=/2_self»]
      """

    law f32_writers_emit_the_rounded_float_or_the_null_sentinel(v),
      requires: is_float(v),
      expects:
        put_32_little(%{x: v}) === <<v::float-little-32>> and
          put_32_big(%{x: v}) === <<v::float-big-32>> and
          put_32_little(%{x: nil}) === <<0x7FC00000::little-32>> and
          put_32_little(%{x: :nan}) === <<0x7FC00000::little-32>> and
          put_32_little(%{}) === <<0x7FC00000::little-32>> and
          put_32_big(%{x: nil}) === <<0x7FC00000::big-32>> and
          put_32_big(%{x: :nan}) === <<0x7FC00000::big-32>> and
          put_32_big(%{}) === <<0x7FC00000::big-32>>,
      proof: ~LEAN"""
      cases v <;> simp [«f32_writers_emit_the_rounded_float_or_the_null_sentinel:requires/1»,
        Erlang.erlang.«is_float/1», Lynx.Term.true, Lynx.Term.false] at requires
      rename_i v
      obtain ⟨l, ls, hl⟩ := GridCodecProofs.FloatWire.float32Ok v Bool.true
      obtain ⟨b, bs, hb⟩ := GridCodecProofs.FloatWire.float32Ok v Bool.false
      simp [«f32_writers_emit_the_rounded_float_or_the_null_sentinel:ensures/1», «put_32_little/1»,
        «put_32_big/1», GridCodecProofs.FloatWire.lookupX, GridCodecProofs.FloatWire.lookupEmpty,
        hl, hb, GridCodecProofs.FloatWire.bits4 l ls, GridCodecProofs.FloatWire.bits4 b bs,
        GridCodecProofs.FloatWire.bytes4 ⟨#[0, 0, 192, 127]⟩ rfl,
        GridCodecProofs.FloatWire.bytes4 ⟨#[127, 192, 0, 0]⟩ rfl,
        Erlang.erlang.«=:=/2_self»]
      """

    law f64_words_read_back_bit_exactly_or_as_nil(word),
      requires: word?(word, 18_446_744_073_709_551_616),
      expects:
        F64.from_bits(word) === nil === (rem(div(word, 4_503_599_627_370_496), 2048) === 2047) and
          reencodes_64?(F64.from_bits(word), word),
      proof: ~LEAN"""
      cases word <;> simp [«f64_words_read_back_bit_exactly_or_as_nil:requires/1», «word?/2»,
        Erlang.erlang.«is_integer/1»] at requires
      rename_i x
      obtain ⟨w, rfl⟩ : ∃ w : Nat, x = w := ⟨x.toNat, by omega⟩
      have h : w < 2 ^ 64 := by omega
      simp only [«f64_words_read_back_bit_exactly_or_as_nil:ensures/1»,
        GridCodecProofs.FloatWire.fromBits64 w h]
      by_cases hx : w / 2 ^ 52 % 2048 < 2047
      · have hx' : w / 4503599627370496 % 2048 < 2047 := hx
        simp only [dif_pos hx]
        simp [«reencodes_64?/2», Erlang.erlang.«is_float/1», GridCodecProofs.FloatWire.floatNotNil,
          GridCodecProofs.FloatWire.exponentTest, hx', GridCodecProofs.FloatWire.reencode64 w h hx,
          Lynx.Term.Bitstring.integerSegment, Erlang.erlang.«=:=/2_self»]
      · have hx' : ¬ (w / 4503599627370496 % 2048 < 2047) := hx
        simp only [dif_neg hx]
        simp [«reencodes_64?/2», GridCodecProofs.FloatWire.exponentTest, hx',
          Erlang.erlang.«=:=/2_self»]
      """

    law f64_getters_and_decoders_read_the_word_at_every_offset(input, offset),
      requires: complete?(input, offset, 8),
      expects:
        (
          little = F64.from_bits(word_64_little(input, offset))
          big = F64.from_bits(word_64_big(input, offset))
          field = binary_part(input, offset, 8)

          F64.get_value(input, offset, :little) === little and
            get_64_little(input, offset) === little and
            decode_64_little(field) === little and F64.get_value(input, offset, :big) === big and
            get_64_big(input, offset) === big and decode_64_big(field) === big
        ),
      proof: ~LEAN"""
      obtain ⟨bytes, index, rfl, rfl, fits⟩ :=
        GridCodecProofs.FloatWire.completeInput input offset 8 requires
      have skipped := GridCodecProofs.matchBinary_wireBytes bytes index (by omega)
      have part := GridCodecProofs.binaryPart_wireBytes bytes index 8 fits
      simp only [Int.cast_ofNat_Int] at part
      have l := GridCodecProofs.FloatWire.word64 (bytes.drop index) true (by simp; omega)
      have b := GridCodecProofs.FloatWire.word64 (bytes.drop index) false (by simp; omega)
      have fl := GridCodecProofs.FloatWire.word64 ((bytes.drop index).take 8) true (by simp; omega)
      have fb := GridCodecProofs.FloatWire.word64 ((bytes.drop index).take 8) false (by simp; omega)
      have rest : ((bytes.drop index).take 8).drop 8 = [] := by simp
      simp only [List.take_take, Nat.min_self, rest] at fl fb
      obtain ⟨tl, htl⟩ := GridCodecProofs.FloatWire.fromBits64Ok
        (Lynx.Term.Bitstring.decodeInteger
          (Lynx.Term.Bitstring.toBits ⟨((bytes.drop index).take 8).toArray⟩ 0) true : Nat)
      obtain ⟨tb, htb⟩ := GridCodecProofs.FloatWire.fromBits64Ok
        (Lynx.Term.Bitstring.decodeInteger
          (Lynx.Term.Bitstring.toBits ⟨((bytes.drop index).take 8).toArray⟩ 0) false : Nat)
      have tail := GridCodecProofs.matchTail_wireBytes ((bytes.drop index).drop 8)
      have done := GridCodecProofs.FloatWire.endEmpty
      dsimp only [GridCodecProofs.wireBytes] at skipped part l b fl fb tail done ⊢
      simp only [«f64_getters_and_decoders_read_the_word_at_every_offset:ensures/2»,
        «word_64_little/2», «word_64_big/2», «get_64_little/2», «get_64_big/2»,
        «decode_64_little/1», «decode_64_big/1», Elixir.GridCodec.Types.F64.«get_value/3»,
        skipped, part, l, b, fl, fb, tail, done, Lynx.Term.Bitstring.extract_some, Lynx.Except.ok_bind, htl, htb]
      simp [htl, htb, Erlang.erlang.«=:=/2_self»]
      """

    law f32_getters_and_decoders_read_the_word_at_every_offset(input, offset),
      requires: complete?(input, offset, 4),
      expects:
        (
          little = F32.from_bits(word_32_little(input, offset))
          big = F32.from_bits(word_32_big(input, offset))
          field = binary_part(input, offset, 4)

          F32.get_value(input, offset, :little) === little and
            get_32_little(input, offset) === little and
            decode_32_little(field) === little and F32.get_value(input, offset, :big) === big and
            get_32_big(input, offset) === big and decode_32_big(field) === big
        ),
      proof: ~LEAN"""
      obtain ⟨bytes, index, rfl, rfl, fits⟩ :=
        GridCodecProofs.FloatWire.completeInput input offset 4 requires
      have skipped := GridCodecProofs.matchBinary_wireBytes bytes index (by omega)
      have part := GridCodecProofs.binaryPart_wireBytes bytes index 4 fits
      simp only [Int.cast_ofNat_Int] at part
      have l := GridCodecProofs.FloatWire.word32 (bytes.drop index) true (by simp; omega)
      have b := GridCodecProofs.FloatWire.word32 (bytes.drop index) false (by simp; omega)
      have fl := GridCodecProofs.FloatWire.word32 ((bytes.drop index).take 4) true (by simp; omega)
      have fb := GridCodecProofs.FloatWire.word32 ((bytes.drop index).take 4) false (by simp; omega)
      have rest : ((bytes.drop index).take 4).drop 4 = [] := by simp
      simp only [List.take_take, Nat.min_self, rest] at fl fb
      obtain ⟨tl, htl⟩ := GridCodecProofs.FloatWire.fromBits32Ok
        (Lynx.Term.Bitstring.decodeInteger
          (Lynx.Term.Bitstring.toBits ⟨((bytes.drop index).take 4).toArray⟩ 0) true : Nat)
      obtain ⟨tb, htb⟩ := GridCodecProofs.FloatWire.fromBits32Ok
        (Lynx.Term.Bitstring.decodeInteger
          (Lynx.Term.Bitstring.toBits ⟨((bytes.drop index).take 4).toArray⟩ 0) false : Nat)
      have tail := GridCodecProofs.matchTail_wireBytes ((bytes.drop index).drop 4)
      have done := GridCodecProofs.FloatWire.endEmpty
      dsimp only [GridCodecProofs.wireBytes] at skipped part l b fl fb tail done ⊢
      simp only [«f32_getters_and_decoders_read_the_word_at_every_offset:ensures/2»,
        «word_32_little/2», «word_32_big/2», «get_32_little/2», «get_32_big/2»,
        «decode_32_little/1», «decode_32_big/1», Elixir.GridCodec.Types.F32.«get_value/3»,
        skipped, part, l, b, fl, fb, tail, done, Lynx.Term.Bitstring.extract_some, Lynx.Except.ok_bind, htl, htb]
      simp [htl, htb, Erlang.erlang.«=:=/2_self»]
      """

    law f32_words_read_as_the_beam_reads_float_segments(word),
      requires: word?(word, 4_294_967_296),
      expects:
        F32.from_bits(word) ===
          (case <<word::32>> do
             <<float::float-32>> -> float
             _ -> nil
           end),
      proof: ~LEAN"""
      cases word <;> simp [«f32_words_read_as_the_beam_reads_float_segments:requires/1», «word?/2»,
        Erlang.erlang.«is_integer/1»] at requires
      rename_i x
      obtain ⟨t, ht⟩ := GridCodecProofs.FloatWire.fromBits32Ok x
      change (do
          let a ← Elixir.GridCodec.Types.F32.«from_bits/1» (.integer x)
          let b ← Elixir.GridCodec.Types.F32.«from_bits/1» (.integer x)
          Erlang.erlang.«=:=/2» a b) = _
      simp [ht, Erlang.erlang.«=:=/2_self»]
      """
  end
end
