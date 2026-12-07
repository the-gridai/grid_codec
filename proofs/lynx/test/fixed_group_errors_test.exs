defmodule GridCodec.Lynx.FixedGroupErrorsTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Group

  defp outcome(bytes, parser, entry_decoder, batch_decoder, reader_width, null_block) do
    try do
      case parser do
        :plain ->
          Group.parse_with_rest!(bytes, entry_decoder)

        :batch ->
          Group.parse_with_rest!(bytes, entry_decoder, batch_decoder)

        :versioned ->
          Group.parse_with_rest!(bytes, entry_decoder, batch_decoder, reader_width, null_block)
      end

      :accepted
    catch
      :error, %ArgumentError{message: message} -> {:argument_error, message}
    end
  end

  defp outcomes(bytes, entry_decoder, batch_decoder, reader_width, null_block) do
    {outcome(bytes, :plain, entry_decoder, batch_decoder, reader_width, null_block),
     outcome(bytes, :batch, entry_decoder, batch_decoder, reader_width, null_block),
     outcome(bytes, :versioned, entry_decoder, batch_decoder, reader_width, null_block)}
  end

  defp malformed?(<<a, b, c, d, body::binary>>) do
    width = a + 256 * b
    count = c + 256 * d
    (width == 0 and count > 0) or byte_size(body) < width * count
  end

  defp malformed?(_bytes), do: true

  defp diagnostic(<<a, b, c, d, body::binary>>) do
    width = a + 256 * b
    count = c + 256 * d

    if width == 0 and count > 0 do
      "Nonempty fixed groups require a positive entry size"
    else
      "Insufficient group data: need " <>
        Integer.to_string(width * count) <> " bytes, have " <> Integer.to_string(byte_size(body))
    end
  end

  defp diagnostic(bytes) do
    "Group binary too short: " <> Integer.to_string(byte_size(bytes)) <> " bytes, need 4"
  end

  defp expected_outcomes(bytes) do
    expected = {:argument_error, diagnostic(bytes)}
    {expected, expected, expected}
  end

  laws "fixed group malformed input diagnostics",
    options: [maxRecDepth: 8192, maxHeartbeats: 2_000_000] do
    prelude "lean"
    postlude("error_lean")

    # The constructor reduces a keyword list. It never dispatches to other enumerables.
    cutoff &Enumerable.reduce/3
    cutoff &Enum.reduce_range/5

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

    termination_suffix &ArgumentError.exception/1, ~LEAN"""
    termination_by match _0 with
      | .bitstring _ 0 _ => 1
      | _ => 0
    decreasing_by decide
    """

    law raising_fixed_group_parsers_report_wire_errors(
          bytes,
          entry_decoder,
          batch_decoder,
          reader_width,
          null_block
        ),
        requires: is_binary(bytes) and malformed?(bytes),
        ensures:
          outcomes(bytes, entry_decoder, batch_decoder, reader_width, null_block) ===
            expected_outcomes(bytes),
        proof: ~LEAN"""
        cases bytes <;>
          simp [«raising_fixed_group_parsers_report_wire_errors:requires/5», Erlang.erlang.«is_binary/1»] at requires
        rename_i storage last valid
        by_cases aligned : last = 0
        · subst last
          refine ⟨1, fun depth enough => ?_⟩
          cases depth with
          | zero => omega
          | succ remaining =>
            have measure (data : List UInt8) := GridCodecProofs.byteSize_wireBytes data
            have exception := GridCodecProofs.argumentError_message remaining
            have interpolation := GridCodecProofs.interpolateInt
            have integer := GridCodecProofs.integer_to_binary_bytes
            have segment := GridCodecProofs.binarySegment_wireBytes
            have append := GridCodecProofs.append_wireBytes
            have shortPrefix :
                Lynx.Term.Bitstring.integerSegment (.integer 1751875666818666326922864451130845756079918869909073050144) (.integer 192) 1 false =
                  .ok (GridCodecProofs.wireBytes [71, 114, 111, 117, 112, 32, 98, 105, 110, 97, 114, 121, 32, 116, 111, 111, 32, 115, 104, 111, 114, 116, 58, 32]) := by cbv
            have shortMiddle :
                Lynx.Term.Bitstring.integerSegment (.integer 2565777561109056198053940519968) (.integer 104) 1 false =
                  .ok (GridCodecProofs.wireBytes [32, 98, 121, 116, 101, 115, 44, 32, 110, 101, 101, 100, 32]) := by cbv
            have shortEnd :
                Lynx.Term.Bitstring.integerSegment (.integer 656839055643918386701808773111860) (.integer 112) 1 false =
                  .ok (GridCodecProofs.wireBytes [32, 98, 121, 116, 101, 115, 44, 32, 110, 101, 101, 100, 32, 52]) := by cbv
            have truncatedPrefix :
                Lynx.Term.Bitstring.integerSegment (.integer 506805236658198441587582212811507085992774746349980448568603999446852640) (.integer 240) 1 false =
                  .ok (GridCodecProofs.wireBytes [73, 110, 115, 117, 102, 102, 105, 99, 105, 101, 110, 116, 32, 103, 114, 111, 117, 112, 32, 100, 97, 116, 97, 58, 32, 110, 101, 101, 100, 32]) := by cbv
            have truncatedMiddle :
                Lynx.Term.Bitstring.integerSegment (.integer 2565777561109056198028104721696) (.integer 104) 1 false =
                  .ok (GridCodecProofs.wireBytes [32, 98, 121, 116, 101, 115, 44, 32, 104, 97, 118, 101, 32]) := by cbv
            have digitFour : GridCodecProofs.decimalBytes 4 = [52] := by
              have digits : Nat.toDigits 10 4 = ['4'] := by
                rw [Nat.toDigits_of_lt_base (by decide : 4 < 10)]
                simp
              simp [GridCodecProofs.decimalBytes, Int.repr_eq_ite, Nat.repr_eq_ofList_toDigits, digits]
              <;> rfl
            rcases storage with ⟨⟨wire⟩⟩
            change Lynx.apply «raising_fixed_group_parsers_report_wire_errors:ensures/5»
              Erlang.program.fun_table (remaining + 1)
                (GridCodecProofs.wireBytes wire) entry_decoder batch_decoder reader_width null_block = _
            have size := measure wire
            have readByte (byte : UInt8) (tail : List UInt8) :
                Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
                    (.integer 8) 1 false false =
                  some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
              Lynx.Term.Bitstring.matchInteger_byte byte tail _
            by_cases short : wire.length < 4
            · have readEmpty :
                  Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes []) (.integer 8) 1 false false =
                    none := by cbv
              rcases wire with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, rest⟩⟩⟩⟩
              all_goals try (simp only [List.length_cons] at short; omega)
              all_goals
                simp [Lynx.apply_eq, «raising_fixed_group_parsers_report_wire_errors:ensures/5»,
                  «outcomes/5», «outcome/6», «expected_outcomes/1», «diagnostic/1»,
                  Elixir.GridCodec.Group.«parse_with_rest!/2», Elixir.GridCodec.Group.«parse_with_rest!/3»,
                  Elixir.GridCodec.Group.«parse_with_rest!/5», size, readByte, readEmpty,
                  Lynx.Term.Bitstring.extract,
                  interpolation, integer, segment, append, shortPrefix, shortMiddle, shortEnd, digitFour,
                  exception, ↓GridCodecProofs.argumentError_keys, GridCodecProofs.argumentErrorBindings, Bind.bind, Except.bind, Pure.pure, Except.pure,
                  Lynx.Except.tryWith, Lynx.Exception.classTerm, Lynx.Exception.reason,
                  Lynx.Term.getMapKeys, Erlang.erlang.«=:=/2»]
            · rcases wire with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, body⟩⟩⟩⟩
              all_goals try (simp at short; done)
              have readWord := GridCodecProofs.matchInteger_wireLE16
              have tailIsBinary := GridCodecProofs.matchTail_wireBytes
              have bodySize := measure body
              let width : Int := (a.toNat : Int) + 256 * (b.toNat : Int)
              let count : Int := (c.toNat : Int) + 256 * (d.toNat : Int)
              have enoughHeader : ¬ ((body.length : Int) + 1 + 1 + 1 + 1 < 4) := by omega
              have sizeOrder : count * width = width * count := Int.mul_comm count width
              have malformedWire := requires.2
              change «malformed?/1» (GridCodecProofs.wireBytes (a :: b :: c :: d :: body)) = _ at malformedWire
              have invalid : (width = 0 ∧ 0 < count) ∨ (body.length : Int) < width * count := by
                by_cases zeroWidth : width = 0 <;> by_cases positive : 0 < count <;>
                  by_cases truncated : (body.length : Int) < width * count <;>
                  dsimp only [width, count] at zeroWidth positive truncated ⊢
                all_goals
                  simp [«malformed?/1», readByte, tailIsBinary, bodySize, zeroWidth, positive, truncated,
                    Lynx.Term.Bitstring.extract_some, Lynx.Except.andAlso,
                    Lynx.Except.orElse, Lynx.Term.true, Lynx.Term.false,
                    Erlang.erlang.«==/2»] at malformedWire ⊢
              by_cases zero : width = 0
              · have positive : 0 < count := by
                  rcases invalid with h | h
                  · exact h.2
                  · simp [zero] at h
                    omega
                have literal :
                    Elixir.GridCodec.Group.lynx_literal_xd3qdqfx =
                      GridCodecProofs.wireBytes [78, 111, 110, 101, 109, 112, 116, 121, 32, 102, 105,
                        120, 101, 100, 32, 103, 114, 111, 117, 112, 115, 32, 114, 101, 113, 117, 105,
                        114, 101, 32, 97, 32, 112, 111, 115, 105, 116, 105, 118, 101, 32, 101, 110,
                        116, 114, 121, 32, 115, 105, 122, 101] := rfl
                have referenceLiteral : lynx_literal_xd3qdqfx = Elixir.GridCodec.Group.lynx_literal_xd3qdqfx := rfl
                dsimp only [width, count] at zero positive
                simp [Lynx.apply_eq, «raising_fixed_group_parsers_report_wire_errors:ensures/5»,
                  «outcomes/5», «outcome/6», «expected_outcomes/1», «diagnostic/1»,
                  Elixir.GridCodec.Group.«parse_with_rest!/2», Elixir.GridCodec.Group.«parse_with_rest!/3»,
                  Elixir.GridCodec.Group.«parse_with_rest!/5», Elixir.GridCodec.Group.«parse_with_rest!/6»,
                  Elixir.GridCodec.Group.«parse_with_rest!/8», size, enoughHeader, readWord, readByte, tailIsBinary,
                  zero, positive, referenceLiteral, literal, exception, ↓GridCodecProofs.argumentError_keys, GridCodecProofs.argumentErrorBindings,
                  Bind.bind, Except.bind, Pure.pure, Except.pure,
                  Lynx.Term.Bitstring.extract_some, Lynx.Except.tryWith, Lynx.Exception.classTerm, Lynx.Exception.reason,
                  Lynx.Term.getMapKeys, Erlang.erlang.«==/2», Erlang.erlang.«=:=/2»]
              · have truncated : (body.length : Int) < width * count := by
                  rcases invalid with h | h
                  · exact False.elim (zero h.1)
                  · exact h
                dsimp only [width, count] at zero truncated sizeOrder
                simp [Lynx.apply_eq, «raising_fixed_group_parsers_report_wire_errors:ensures/5»,
                  «outcomes/5», «outcome/6», «expected_outcomes/1», «diagnostic/1»,
                  Elixir.GridCodec.Group.«parse_with_rest!/2», Elixir.GridCodec.Group.«parse_with_rest!/3»,
                  Elixir.GridCodec.Group.«parse_with_rest!/5», Elixir.GridCodec.Group.«parse_with_rest!/6»,
                  Elixir.GridCodec.Group.«parse_with_rest!/8», size, enoughHeader, readWord, readByte, tailIsBinary,
                  zero, bodySize, truncated, sizeOrder, interpolation, integer, segment, append, truncatedPrefix,
                  truncatedMiddle, exception, ↓GridCodecProofs.argumentError_keys, GridCodecProofs.argumentErrorBindings, Bind.bind, Except.bind, Pure.pure, Except.pure,
                  Lynx.Term.Bitstring.extract_some, Lynx.Except.tryWith, Lynx.Exception.classTerm, Lynx.Exception.reason,
                  Lynx.Term.getMapKeys, Erlang.erlang.«==/2», Erlang.erlang.«=:=/2»]
        · simp [aligned] at requires
        """
  end
end
