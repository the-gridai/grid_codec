defmodule GridCodec.Lynx.VariableAndCompositeTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.Types.{Permissions, PriceRecord, Side, Symbol, UserRecord}
  alias GridCodec.Types

  alias GridCodec.Types.{
    DateTimeMicros,
    DateTimeNanos,
    TimestampMicros,
    TimestampNanos,
    UUID,
    UUIDString
  }

  require PriceRecord
  require UserRecord

  @uuid <<0x55, 0x0E, 0x84, 0, 0xE2, 0x9B, 0x41, 0xD4, 0xA7, 0x16, 0x44, 0x66, 0x55, 0x44, 0, 0>>
  @uuid_text "550e8400-e29b-41d4-a716-446655440000"
  @uuid_timestamp_limit Integer.pow(2, 48)
  @uuid_trailing_limit Integer.pow(2, 76)

  laws "length-prefixed strings", options: [maxRecDepth: 8192] do
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1

    law lengths_count_bytes_and_payload_is_preserved,
      ensures:
        Types.String.encode8("é") === <<2, 0xC3, 0xA9>> and
          Types.String.encode16("é") === <<2, 0, 0xC3, 0xA9>> and
          Types.String.encode32("é") === <<2, 0, 0, 0, 0xC3, 0xA9>>

    law decoding_preserves_the_remainder,
      ensures:
        Types.String.decode8(<<2, 0, 255, 7>>) === {<<0, 255>>, <<7>>} and
          Types.String.decode16(<<2, 0, 0, 255, 7>>) === {<<0, 255>>, <<7>>} and
          Types.String.decode32(<<2, 0, 0, 0, 0, 255, 7>>) === {<<0, 255>>, <<7>>}

    law normalizes_empty_and_nil,
      ensures:
        Types.String.encode8("") === Types.String.encode8(nil) and
          Types.String.encode16("") === Types.String.encode16(nil) and
          Types.String.encode32("") === Types.String.encode32(nil) and
          Types.String.decode8(<<0, 7>>) === {nil, <<7>>} and
          Types.String.decode16(<<0, 0, 7>>) === {nil, <<7>>} and
          Types.String.decode32(<<0, 0, 0, 0, 7>>) === {nil, <<7>>}
  end

  laws "UUID representations", options: [maxRecDepth: 8192] do
    # These vectors use the raw getter, version extraction, or the null branch.
    cutoff &UUIDString.format_uuid/1

    law raw_uuid_and_null,
      ensures:
        UUID.get_value(<<9, @uuid::binary, 7>>, 1, :little) === @uuid and
          UUID.get_value(<<0::128>>, 0, :little) === nil

    law uuid_v7_timestamp_uses_the_leading_48_bits,
      ensures:
        UUID.v7_timestamp(<<1, 2, 3, 4, 5, 6, 0x70, 0::72>>) === 0x010203040506 and
          UUID.v7_timestamp(@uuid) === nil

    law text_and_prefixed_id_getters_return_nil_for_zero_wire_value,
      ensures:
        UUIDString.get_value(<<0::128>>, 0, :little) === nil and
          UserRecord.get(<<17, 0, 20, 0, 0, 0, 1, 0, 0::136>>, :id) === nil
  end

  # Reduction of the full UUID text conversions exceeds the proof budget.
  test "UUID text conversion and a prefixed ID getter on the BEAM" do
    assert UUIDString.parse_uuid_string!(@uuid_text) === @uuid
    assert UUIDString.parse_uuid_nodash!("550E8400E29B41D4A716446655440000") === @uuid
    assert UUIDString.get_value(@uuid, 0, :little) === @uuid_text

    assert UserRecord.get(<<17, 0, 20, 0, 0, 0, 1, 0, 0xA5, @uuid::binary>>, :id) ===
             "user-" <> @uuid_text
  end

  laws "all UUIDv7 timestamps", options: [maxRecDepth: 8192] do
    prelude "lean"

    law uuid_v7_reads_every_timestamp_independently_of_trailing_bits(timestamp, trailing),
      requires:
        is_integer(timestamp) and timestamp >= 0 and timestamp < @uuid_timestamp_limit and
          is_integer(trailing) and trailing >= 0 and trailing < @uuid_trailing_limit,
      ensures: UUID.v7_timestamp(<<timestamp::48, 7::4, trailing::76>>) === timestamp,
      proof: ~LEAN"""
      cases timestamp <;> cases trailing <;>
        simp [«uuid_v7_reads_every_timestamp_independently_of_trailing_bits:requires/2»,
          Erlang.erlang.«is_integer/1»] at requires
      rename_i ts tail
      have domain : 0 ≤ ts ∧ ts < 281474976710656 ∧ 0 ≤ tail ∧ tail < 75557863725914323419136 := by
        simpa [Lynx.Term.true, Lynx.Term.false, and_assoc] using requires
      obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le domain.1
      obtain ⟨m, rfl⟩ := Int.eq_ofNat_of_zero_le domain.2.2.1
      let timeBits := Lynx.Term.Bitstring.integerBits n 48 false
      let versionBits := Lynx.Term.Bitstring.integerBits 7 4 false
      let trailingBits := Lynx.Term.Bitstring.integerBits m 76 false
      have timeSegment :
          Lynx.Term.Bitstring.integerSegment (.integer n) (.integer 48) 1 false =
            .ok (Lynx.Term.Bitstring.ofBits timeBits) :=
        Lynx.Term.Bitstring.integerSegment_bits n 48
      have versionSegment :
          Lynx.Term.Bitstring.integerSegment (.integer 7) (.integer 4) 1 false =
            .ok (Lynx.Term.Bitstring.ofBits versionBits) :=
        Lynx.Term.Bitstring.integerSegment_bits 7 4
      have trailingSegment :
          Lynx.Term.Bitstring.integerSegment (.integer m) (.integer 76) 1 false =
            .ok (Lynx.Term.Bitstring.ofBits trailingBits) :=
        Lynx.Term.Bitstring.integerSegment_bits m 76
      have readTime :
          Lynx.Term.Bitstring.matchInteger (Lynx.Term.Bitstring.ofBits (timeBits ++ (versionBits ++ trailingBits)))
              (.integer 48) 1 false false =
            some (.integer n, Lynx.Term.Bitstring.ofBits (versionBits ++ trailingBits)) := by
        have matched := Lynx.Term.Bitstring.matchInteger_prefix timeBits (versionBits ++ trailingBits)
        have decoded : Lynx.Term.Bitstring.decodeInteger timeBits false = n := by
          rw [Lynx.Term.Bitstring.decodeInteger_integerBits]
          exact Nat.mod_eq_of_lt (by omega)
        rwa [Lynx.Term.Bitstring.integerBits_length, decoded] at matched
      have readVersion :
          Lynx.Term.Bitstring.matchInteger (Lynx.Term.Bitstring.ofBits (versionBits ++ trailingBits))
              (.integer 4) 1 false false =
            some (.integer 7, Lynx.Term.Bitstring.ofBits trailingBits) := by
        have matched := Lynx.Term.Bitstring.matchInteger_prefix versionBits trailingBits
        have decoded : Lynx.Term.Bitstring.decodeInteger versionBits false = 7 := rfl
        rw [Lynx.Term.Bitstring.integerBits_length, decoded] at matched
        exact matched
      have readTail :
          Lynx.Term.Bitstring.matchInteger (Lynx.Term.Bitstring.ofBits trailingBits)
              (.integer 76) 1 false false =
            some (.integer m, Lynx.Term.Bitstring.ofBits []) := by
        have matched := Lynx.Term.Bitstring.matchInteger_prefix trailingBits []
        have decoded : Lynx.Term.Bitstring.decodeInteger trailingBits false = m := by
          rw [Lynx.Term.Bitstring.decodeInteger_integerBits]
          exact Nat.mod_eq_of_lt (by omega)
        rwa [List.append_nil, Lynx.Term.Bitstring.integerBits_length, decoded] at matched
      have atEnd : Lynx.Term.Bitstring.matchEnd (Lynx.Term.Bitstring.ofBits []) = true := rfl
      simp [«uuid_v7_reads_every_timestamp_independently_of_trailing_bits:ensures/2»,
        timeSegment, versionSegment, trailingSegment, Except.bind, Lynx.Term.Bitstring.append_bits,
        Elixir.GridCodec.Types.UUID.«v7_timestamp/1», readTime, readVersion, readTail, atEnd,
        Lynx.Term.Bitstring.extract_some, Erlang.erlang.«=:=/2»]
      """
  end

  laws "integer timestamp and decimal representations", options: [maxRecDepth: 8192] do
    cutoff &DateTime.to_unix/2
    cutoff &DateTime.from_unix!/2
    cutoff &ArgumentError.exception/1
    cutoff &Kernel.inspect/1
    cutoff &Types.Decimal.from_float/1

    law unix_timestamps_use_signed_little_endian_and_zero_null,
      ensures:
        TimestampMicros.encode_value(-257) === <<255, 254, 255, 255, 255, 255, 255, 255>> and
          TimestampNanos.encode_value(-257) === <<255, 254, 255, 255, 255, 255, 255, 255>> and
          TimestampMicros.get_value(<<255, 254, 255, 255, 255, 255, 255, 255>>, 0, :little) ===
            -257 and
          TimestampNanos.get_value(<<0::64>>, 0, :little) === nil

    law datetime_integer_wire_and_null,
      ensures:
        DateTimeMicros.encode_value(1_000) === <<0xE8, 3, 0, 0, 0, 0, 0, 0>> and
          DateTimeNanos.encode_value(1_000) === <<0xE8, 3, 0, 0, 0, 0, 0, 0>> and
          DateTimeMicros.get_value(<<0::64>>, 0, :little) === nil and
          DateTimeNanos.get_value(<<0::64>>, 0, :little) === nil

    law decimal_mantissa_and_exponent,
      ensures:
        Types.Decimal.encode_value({-257, -2}) === <<255, 254, 255, 255, 255, 255, 255, 255, 254>> and
          Types.Decimal.decode_binary(<<255, 254, 255, 255, 255, 255, 255, 255, 254>>) ===
            %Decimal{sign: -1, coef: 257, exp: -2}

    law positive_decimal_uses_the_same_wire_format,
      ensures:
        PriceRecord.get(<<9, 0, 21, 0, 0, 0, 1, 0, 1, 1, 0, 0, 0, 0, 0, 0, 254>>, :price) ===
          %Decimal{sign: 1, coef: 257, exp: -2}

    law decimal_null_ignores_exponent,
      ensures: Types.Decimal.decode_binary(<<0, 0, 0, 0, 0, 0, 0, 128, 127>>) === nil
  end

  laws "custom type wire formats", options: [maxRecDepth: 8192] do
    prelude "lean"
    # MapSet construction uses a list. Its other Enumerable paths stay unreachable.
    cutoff &Kernel.inspect/1
    cutoff &Enumerable.reduce/3
    cutoff &:lists.seq/3
    cutoff &Enum.reduce_range/5
    cutoff &ArgumentError.exception/1

    termination_suffix &Permissions.encode/1, ~LEAN"""
    termination_by match _0 with
      | .atom "nil" => 1
      | _ => 0
    decreasing_by decide
    """

    law enum_known_unknown_and_null,
      ensures:
        Side.encode(:ask) === <<2>> and
          Side.decode(<<1, 7>>) === {:bid, <<7>>} and
          Side.decode(<<100, 7>>) === {100, <<7>>} and
          Side.decode(<<255, 7>>) === {nil, <<7>>}

    law bitset_flag_positions,
      ensures:
        Permissions.encode(MapSet.new([:read, :write])) === <<1, 2>> and
          Permissions.to_integer(Permissions.decode(<<0x81, 0x82>>)) === 513,
      proof: ~LEAN"""
      apply GridCodecProofs.at_depth 4
      intro extra
      cbv
      """

    law char_array_padding_and_truncation,
      ensures:
        Symbol.encode("xy") === <<?x, ?y, 0, 0>> and
          Symbol.encode("abcdef") === "abcd" and
          Symbol.decode(<<?x, ?y, 0, ?z, 7>>) === "xy",
      proof: ~LEAN"""
      have firstNul := Erlang.binary.match_first 0 [120, 121] [122] (by decide)
      simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil] at firstNul
      cbv <;> rw [firstNul] <;> cbv
      """
  end
end
