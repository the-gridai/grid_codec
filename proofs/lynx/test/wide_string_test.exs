defmodule GridCodec.Lynx.WideStringTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.String, as: WireString
  alias GridCodec.Types.{String16, String32}

  defp complete16?(<<a, b, body::binary>>), do: byte_size(body) >= a + 256 * b
  defp complete16?(_), do: false

  defp reference16(<<a, b, body::binary>>), do: split_at_length(body, a + 256 * b)

  defp complete32?(<<a, b, c, d, body::binary>>),
    do: byte_size(body) >= a + 256 * b + 65_536 * c + 16_777_216 * d

  defp complete32?(_), do: false

  defp reference32(<<a, b, c, d, body::binary>>),
    do: split_at_length(body, a + 256 * b + 65_536 * c + 16_777_216 * d)

  defp split_at_length(body, 0), do: {nil, body}

  defp split_at_length(body, length) do
    <<payload::binary-size(^length), suffix::binary>> = body
    {payload, suffix}
  end

  defp encode_reference16(input) do
    length = byte_size(input)
    <<rem(length, 256), div(length, 256), input::binary>>
  end

  defp encode_reference32(input) do
    length = byte_size(input)
    high_word = div(length, 65_536)

    <<rem(length, 256), div(length, 256), rem(high_word, 256), div(high_word, 256),
      input::binary>>
  end

  laws "length-prefixed string wire formats", options: [maxRecDepth: 8192] do
    prelude "lean"

    # Complete frames and in-range values never reach these diagnostics.
    cutoff &String.Chars.to_string/1
    cutoff &ArgumentError.exception/1

    law string16_decodes_every_complete_wire(wire),
      requires: is_binary(wire) and byte_size(wire) >= 2 and complete16?(wire),
      expects:
        WireString.decode16(wire) === reference16(wire) and
          WireString.decode(wire) === reference16(wire) and
          String16.decode(wire) === reference16(wire),
      proof: ~LEAN"""
      cases wire <;>
        simp [«string16_decodes_every_complete_wire:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      · subst last
        have enough : (2 : Int) ≤ storage.size := by
          simpa [Erlang.erlang.«byte_size/1»] using requires.1
        rcases storage with ⟨⟨wire⟩⟩
        rcases wire with _ | ⟨a, _ | ⟨b, body⟩⟩
        all_goals try simp [ByteArray.size] at enough
        change «string16_decodes_every_complete_wire:ensures/1» (GridCodecProofs.wireBytes (a :: b :: body)) = _
        have complete := requires.2
        change «complete16?/1» (GridCodecProofs.wireBytes (a :: b :: body)) = _ at complete
        let length : Int := (a.toNat : Int) + 256 * b.toNat
        have readByte (byte : UInt8) (tail : List UInt8) :
            Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
              (.integer 8) 1 false false = some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
          Lynx.Term.Bitstring.matchInteger_byte byte tail _
        have fits : length ≤ (body.length : Int) := by
          simpa [«complete16?/1», readByte, GridCodecProofs.matchTail_wireBytes,
            Lynx.Term.Bitstring.extract_some, GridCodecProofs.byteSize_wireBytes,
            Bind.bind, Except.bind, Lynx.Term.true, Lynx.Term.false, length] using complete
        have nonnegative : 0 ≤ length := by dsimp [length]; omega
        have readPayload := GridCodecProofs.matchBinary_wireBytes body length.toNat (by omega)
        rw [Int.toNat_of_nonneg nonnegative] at readPayload
        dsimp only [length] at readPayload
        by_cases zero : length = 0 <;> dsimp only [length] at zero
        all_goals
          simp [«string16_decodes_every_complete_wire:ensures/1», Elixir.GridCodec.Types.String.«decode16/1», Elixir.GridCodec.Types.String.«decode/1»,
            Elixir.GridCodec.Types.String16.«decode/1»,
            «reference16/1», «split_at_length/2», GridCodecProofs.matchInteger_wireLE16,
            readByte, readPayload, zero, GridCodecProofs.matchTail_wireBytes, GridCodecProofs.matchBitTail_wireBytes, Lynx.Term.Bitstring.extract_some,
            Pure.pure, Except.pure, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """

    law string32_decodes_every_complete_wire(wire),
      requires: is_binary(wire) and byte_size(wire) >= 4 and complete32?(wire),
      expects:
        WireString.decode32(wire) === reference32(wire) and
          String32.decode(wire) === reference32(wire),
      proof: ~LEAN"""
      cases wire <;>
        simp [«string32_decodes_every_complete_wire:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      · subst last
        have enough : (4 : Int) ≤ storage.size := by
          simpa [Erlang.erlang.«byte_size/1»] using requires.1
        rcases storage with ⟨⟨wire⟩⟩
        rcases wire with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, body⟩⟩⟩⟩
        all_goals try simp [ByteArray.size] at enough
        change «string32_decodes_every_complete_wire:ensures/1» (GridCodecProofs.wireBytes (a :: b :: c :: d :: body)) = _
        have complete := requires.2
        change «complete32?/1» (GridCodecProofs.wireBytes (a :: b :: c :: d :: body)) = _ at complete
        let length : Int := (a.toNat : Int) + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat
        have readByte (byte : UInt8) (tail : List UInt8) :
            Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
              (.integer 8) 1 false false = some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
          Lynx.Term.Bitstring.matchInteger_byte byte tail _
        have fits : length ≤ (body.length : Int) := by
          simpa [«complete32?/1», readByte, GridCodecProofs.matchTail_wireBytes,
            Lynx.Term.Bitstring.extract_some, GridCodecProofs.byteSize_wireBytes,
            Bind.bind, Except.bind, Lynx.Term.true, Lynx.Term.false, length] using complete
        have nonnegative : 0 ≤ length := by dsimp [length]; omega
        have readPayload := GridCodecProofs.matchBinary_wireBytes body length.toNat (by omega)
        rw [Int.toNat_of_nonneg nonnegative] at readPayload
        dsimp only [length] at readPayload
        by_cases zero : length = 0 <;> dsimp only [length] at zero
        all_goals
          simp [«string32_decodes_every_complete_wire:ensures/1», Elixir.GridCodec.Types.String.«decode32/1»,
            Elixir.GridCodec.Types.String32.«decode/1»,
            «reference32/1», «split_at_length/2», GridCodecProofs.matchInteger_wireLE32,
            readByte, readPayload, zero, GridCodecProofs.matchTail_wireBytes, GridCodecProofs.matchBitTail_wireBytes, Lynx.Term.Bitstring.extract_some,
            Pure.pure, Except.pure, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """

    law string16_encodes_every_supported_binary(input),
      requires: is_binary(input) and byte_size(input) <= 65_535,
      expects:
        WireString.encode16(input) === encode_reference16(input) and
          WireString.encode(input) === encode_reference16(input) and
          String16.encode(input) === encode_reference16(input),
      proof: ~LEAN"""
      cases input <;>
        simp [«string16_encodes_every_supported_binary:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      · subst last
        have inRange : (storage.size : Int) ≤ 65535 := by
          simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
        rcases storage with ⟨⟨bytes⟩⟩
        change «string16_encodes_every_supported_binary:ensures/1» (GridCodecProofs.wireBytes bytes) = _
        rw [show (ByteArray.mk bytes.toArray).size = bytes.length by simp [ByteArray.size]] at inRange
        cases bytes with
        | nil =>
          cbv
        | cons byte rest =>
          have nonnegative : (0 : Int) ≤ ((byte :: rest).length : Int) := by omega
          have payload :
              Lynx.Term.Bitstring.binarySegment (GridCodecProofs.wireBytes (byte :: rest)) (.atom "all") 8 =
                .ok (Lynx.Term.Bitstring.ofBits (Lynx.Term.Bitstring.toBits ⟨(byte :: rest).toArray⟩ 0)) := by
            rw [GridCodecProofs.ofBits_wireBytes]
            exact Lynx.Term.Bitstring.binarySegment_aligned _
          have size := GridCodecProofs.byteSize_wireBytes (byte :: rest)
          dsimp only [GridCodecProofs.wireBytes] at size payload
          simp only [List.length_cons, Int.natCast_succ] at inRange nonnegative
          simp [«string16_encodes_every_supported_binary:ensures/1», Elixir.GridCodec.Types.String.«encode16/1», Elixir.GridCodec.Types.String.«encode/1»,
            Elixir.GridCodec.Types.String16.«encode/1»,
            «encode_reference16/1», GridCodecProofs.wireBytes, size, inRange, payload, nonnegative,
            Erlang.erlang.«is_binary/1», Lynx.Except.andAlso, Except.bind,
            Lynx.Term.Bitstring.integerSegment, GridCodecProofs.integerBits_wireLE16,
            Lynx.Term.Bitstring.append_bits, List.append_assoc, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """

    law string32_encodes_every_supported_binary(input),
      requires: is_binary(input) and byte_size(input) <= 4_294_967_295,
      expects:
        WireString.encode32(input) === encode_reference32(input) and
          String32.encode(input) === encode_reference32(input),
      proof: ~LEAN"""
      cases input <;>
        simp [«string32_encodes_every_supported_binary:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      · subst last
        have inRange : (storage.size : Int) ≤ 4294967295 := by
          simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
        rcases storage with ⟨⟨bytes⟩⟩
        change «string32_encodes_every_supported_binary:ensures/1» (GridCodecProofs.wireBytes bytes) = _
        rw [show (ByteArray.mk bytes.toArray).size = bytes.length by simp [ByteArray.size]] at inRange
        cases bytes with
        | nil =>
          cbv
        | cons byte rest =>
          have nonnegative : (0 : Int) ≤ ((byte :: rest).length : Int) := by omega
          have payload :
              Lynx.Term.Bitstring.binarySegment (GridCodecProofs.wireBytes (byte :: rest)) (.atom "all") 8 =
                .ok (Lynx.Term.Bitstring.ofBits (Lynx.Term.Bitstring.toBits ⟨(byte :: rest).toArray⟩ 0)) := by
            rw [GridCodecProofs.ofBits_wireBytes]
            exact Lynx.Term.Bitstring.binarySegment_aligned _
          have size := GridCodecProofs.byteSize_wireBytes (byte :: rest)
          dsimp only [GridCodecProofs.wireBytes] at size payload
          simp only [List.length_cons, Int.natCast_succ] at inRange nonnegative
          have highNonnegative : 0 ≤ ((rest.length : Int) + 1) / 65536 := by omega
          simp [«string32_encodes_every_supported_binary:ensures/1», Elixir.GridCodec.Types.String.«encode32/1»,
            Elixir.GridCodec.Types.String32.«encode/1»,
            «encode_reference32/1», GridCodecProofs.wireBytes, size, inRange, payload, nonnegative,
            Erlang.erlang.«is_binary/1», Lynx.Except.andAlso, Except.bind,
            Lynx.Term.Bitstring.integerSegment, GridCodecProofs.integerBits_wireLE32,
            Int.tmod_eq_emod_of_nonneg highNonnegative, Int.tdiv_eq_ediv_of_nonneg highNonnegative,
            Lynx.Term.Bitstring.append_bits, List.append_assoc, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """

    law longer_strings_encode_nil_as_zero_length,
      expects:
        WireString.encode16(nil) === <<0, 0>> and
          WireString.encode(nil) === <<0, 0>> and
          String16.encode(nil) === <<0, 0>> and
          WireString.encode32(nil) === <<0, 0, 0, 0>> and
          String32.encode(nil) === <<0, 0, 0, 0>>
  end
end
