defmodule GridCodec.Lynx.StringErrorsTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.String, as: WireString
  alias GridCodec.Types.{String8, String16, String32}

  defp encode_outcome(bytes, codec) do
    try do
      case codec do
        :u16 -> WireString.encode16(bytes)
        :u32 -> WireString.encode32(bytes)
        :default -> WireString.encode(bytes)
        :typed16 -> String16.encode(bytes)
        :typed32 -> String32.encode(bytes)
      end

      :accepted
    catch
      :error, %ArgumentError{message: message} -> {:argument_error, message}
    end
  end

  defp observed_overflows(bytes) do
    u32 =
      if byte_size(bytes) > 4_294_967_295 do
        {encode_outcome(bytes, :u32), encode_outcome(bytes, :typed32)}
      else
        :in_range
      end

    {encode_outcome(bytes, :u16), encode_outcome(bytes, :default),
     encode_outcome(bytes, :typed16), u32}
  end

  defp overflow_reference(bytes) do
    length = Integer.to_string(byte_size(bytes))

    u16 =
      {:argument_error,
       "String length " <> length <> " exceeds u16 max (" <> Integer.to_string(65_535) <> ")"}

    u32 =
      if byte_size(bytes) > 4_294_967_295 do
        error = {:argument_error, "String length " <> length <> " exceeds u32 max"}
        {error, error}
      else
        :in_range
      end

    {u16, u16, u16, u32}
  end

  defp short_header_outcome(bytes, width, codec) do
    if byte_size(bytes) < width, do: decode_outcome(bytes, codec), else: :complete_header
  end

  defp observed_short_headers(bytes) do
    {short_header_outcome(bytes, 1, :u8), short_header_outcome(bytes, 1, :typed8),
     short_header_outcome(bytes, 2, :u16), short_header_outcome(bytes, 2, :default),
     short_header_outcome(bytes, 2, :typed16), short_header_outcome(bytes, 4, :u32),
     short_header_outcome(bytes, 4, :typed32)}
  end

  defp short_header_reference(bytes) do
    length = byte_size(bytes)

    error8 =
      if length < 1,
        do: {:argument_error, "Insufficient data for string8 header"},
        else: :complete_header

    error16 =
      if length < 2,
        do: {:argument_error, "Insufficient data for string16 header"},
        else: :complete_header

    error32 =
      if length < 4,
        do: {:argument_error, "Insufficient data for string32 header"},
        else: :complete_header

    {error8, error8, error16, error16, error16, error32, error32}
  end

  defp decode_outcome(bytes, codec) do
    try do
      case codec do
        :u8 -> WireString.decode8(bytes)
        :typed8 -> String8.decode(bytes)
        :u16 -> WireString.decode16(bytes)
        :default -> WireString.decode(bytes)
        :typed16 -> String16.decode(bytes)
        :u32 -> WireString.decode32(bytes)
        :typed32 -> String32.decode(bytes)
      end

      :accepted
    catch
      :error, %ArgumentError{message: message} -> {:argument_error, message}
    end
  end

  defp truncated8?(<<a, body::binary>>), do: byte_size(body) < a
  defp truncated8?(_bytes), do: false

  defp expected8(<<a, body::binary>>) do
    error =
      {:argument_error,
       "Insufficient data for string8: need " <>
         Integer.to_string(a) <>
         " bytes, got " <> Integer.to_string(byte_size(body))}

    {error, error}
  end

  defp observed8(bytes) do
    {decode_outcome(bytes, :u8), decode_outcome(bytes, :typed8)}
  end

  defp truncated16?(<<a, b, body::binary>>), do: byte_size(body) < a + 256 * b
  defp truncated16?(_bytes), do: false

  defp expected16(<<a, b, body::binary>>) do
    error =
      {:argument_error,
       "Insufficient data for string16: need " <>
         Integer.to_string(a + 256 * b) <>
         " bytes, got " <> Integer.to_string(byte_size(body))}

    {error, error, error}
  end

  defp observed16(bytes) do
    {decode_outcome(bytes, :u16), decode_outcome(bytes, :default),
     decode_outcome(bytes, :typed16)}
  end

  defp truncated32?(<<a, b, c, d, body::binary>>),
    do: byte_size(body) < a + 256 * b + 65_536 * c + 16_777_216 * d

  defp truncated32?(_bytes), do: false

  defp expected32(<<a, b, c, d, body::binary>>) do
    error =
      {:argument_error,
       "Insufficient data for string32: need " <>
         Integer.to_string(a + 256 * b + 65_536 * c + 16_777_216 * d) <>
         " bytes, got " <> Integer.to_string(byte_size(body))}

    {error, error}
  end

  defp observed32(bytes) do
    {decode_outcome(bytes, :u32), decode_outcome(bytes, :typed32)}
  end

  laws "length-prefixed string errors",
    options: [maxRecDepth: 8192, maxHeartbeats: 2_000_000] do
    prelude "lean"
    postlude("error_lean")

    # The constructor reduces a keyword list, and interpolation receives only integers.
    cutoff &Enumerable.reduce/3
    cutoff &Enum.reduce_range/5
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

    law longer_strings_reject_lengths_above_their_prefix_limit(bytes),
      requires: is_binary(bytes) and byte_size(bytes) > 65_535,
      ensures: observed_overflows(bytes) === overflow_reference(bytes),
      proof: ~LEAN"""
      cases bytes <;>
        simp [«longer_strings_reject_lengths_above_their_prefix_limit:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      · subst last
        have above16 : (65535 : Int) < storage.size := by
          simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
        rcases storage with ⟨⟨wire⟩⟩
        have length16 : (65535 : Int) < wire.length := by simpa [ByteArray.size] using above16
        cases wire with
        | nil => simp at length16
        | cons head tail =>
          refine ⟨1, fun depth enough => ?_⟩
          cases depth with
          | zero => omega
          | succ remaining =>
            have exception := GridCodecProofs.argumentError_message remaining
            have interpolation := GridCodecProofs.interpolateInt
            have integer := GridCodecProofs.integer_to_binary_bytes
            have segment := GridCodecProofs.binarySegment_wireBytes
            have append := GridCodecProofs.append_wireBytes
            have decimalMax : GridCodecProofs.decimalBytes 65535 = [54, 53, 53, 51, 53] := by
              have digits : Nat.toDigits 10 65535 = ['6', '5', '5', '3', '5'] := by
                simp [Nat.toDigits_eq_ite (by decide : 1 < 10)]
              simp [GridCodecProofs.decimalBytes, Int.repr_eq_ite, Nat.repr_eq_ofList_toDigits, digits]
              <;> rfl
            have literalMax :
                Lynx.Term.bitstring ⟨#[54, 53, 53, 51, 53]⟩ 0 (Lynx.Term.Bitstring.valid_aligned _) =
                  GridCodecProofs.wireBytes [54, 53, 53, 51, 53] := rfl
            have segment (data : List UInt8) :
                Lynx.Term.Bitstring.binarySegment (GridCodecProofs.wireBytes data)
                  (.atom "all") 8 = .ok (GridCodecProofs.wireBytes data) :=
              Lynx.Term.Bitstring.binarySegment_aligned _
            have append (head tail : List UInt8) :
                Lynx.Term.Bitstring.append (GridCodecProofs.wireBytes head) (GridCodecProofs.wireBytes tail) =
                  .ok (GridCodecProofs.wireBytes (head ++ tail)) :=
              Lynx.Term.Bitstring.append_bytes head tail
            have messagePrefix :
                Lynx.Term.Bitstring.integerSegment (.integer 1692665872704436665331455536424992) (.integer 112) 1 false =
                  .ok (GridCodecProofs.wireBytes [83, 116, 114, 105, 110, 103, 32, 108, 101, 110, 103, 116, 104, 32]) := by cbv
            have u16LimitText :
                Lynx.Term.Bitstring.integerSegment (.integer 2822121692328782364417937644468735323938856) (.integer 144) 1 false =
                  .ok (GridCodecProofs.wireBytes [32, 101, 120, 99, 101, 101, 100, 115, 32, 117, 49, 54, 32, 109, 97, 120, 32, 40]) := by cbv
            have u32LimitText :
                Lynx.Term.Bitstring.integerSegment (.integer 43062159611950414496123318290069938552) (.integer 128) 1 false =
                  .ok (GridCodecProofs.wireBytes [32, 101, 120, 99, 101, 101, 100, 115, 32, 117, 51, 50, 32, 109, 97, 120]) := by cbv
            have suffix :
                Lynx.Term.Bitstring.integerSegment (.integer 41) (.integer 8) 1 false =
                  .ok (GridCodecProofs.wireBytes [41]) := by cbv
            change Lynx.apply «longer_strings_reject_lengths_above_their_prefix_limit:ensures/1»
              Erlang.program.fun_table (remaining + 1) (GridCodecProofs.wireBytes (head :: tail)) = _
            have inputShape : GridCodecProofs.wireBytes (head :: tail) =
                .bitstring ⟨(head :: tail).toArray⟩ 0 (Lynx.Term.Bitstring.valid_aligned _) := rfl
            have size := GridCodecProofs.byteSize_wireBytes (head :: tail)
            dsimp only [GridCodecProofs.wireBytes] at size
            simp only [List.length_cons, Int.natCast_succ] at length16
            by_cases length32 : (4294967295 : Int) < (tail.length : Int) + 1 <;>
              simp [Lynx.apply_eq, «longer_strings_reject_lengths_above_their_prefix_limit:ensures/1»,
                «observed_overflows/1», «overflow_reference/1», «encode_outcome/2»,
                Elixir.GridCodec.Types.String.«encode/1», Elixir.GridCodec.Types.String.«encode16/1»,
                Elixir.GridCodec.Types.String.«encode32/1», Elixir.GridCodec.Types.String16.«encode/1»,
                Elixir.GridCodec.Types.String32.«encode/1», inputShape, size,
                Erlang.erlang.«is_binary/1», Int.not_le.mpr length16, length32, Int.not_le.mpr,
                interpolation, integer, decimalMax, literalMax, segment, append,
                messagePrefix, u16LimitText, u32LimitText, suffix,
                exception, ↓GridCodecProofs.argumentError_keys, GridCodecProofs.argumentErrorBindings, Bind.bind, Except.bind, Lynx.Except.andAlso,
                Lynx.Except.tryWith, Lynx.Exception.classTerm, Lynx.Exception.reason,
                Lynx.Term.getMapKeys, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """

    law string_readers_reject_every_short_prefix(bytes),
      requires: is_binary(bytes) and byte_size(bytes) < 4,
      ensures: observed_short_headers(bytes) === short_header_reference(bytes),
      proof: ~LEAN"""
      cases bytes <;>
        simp [«string_readers_reject_every_short_prefix:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      · subst last
        have short : (storage.size : Int) < 4 := by
          simpa [Erlang.erlang.«byte_size/1», Lynx.Term.true, Lynx.Term.false] using requires
        rcases storage with ⟨⟨wire⟩⟩
        have below4 : (wire.length : Int) < 4 := by simpa [ByteArray.size] using short
        have cannotRead (width : Int) (little : Bool) (short : (wire.length : Int) * 8 < width) :
            Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes wire) (.integer width)
              1 false little = none := by
          have unavailable : ¬ width.toNat ≤ wire.length * 8 := by omega
          have nonnegative : 0 ≤ width := by omega
          simp [Lynx.Term.Bitstring.matchInteger, GridCodecProofs.wireBytes,
            GridCodecProofs.aligned_bit_length, ByteArray.size, unavailable, nonnegative]
        have no32 := cannotRead 32 true (by omega)
        refine ⟨1, fun depth enough => ?_⟩
        cases depth with
        | zero => omega
        | succ remaining =>
          change Lynx.apply «string_readers_reject_every_short_prefix:ensures/1»
            Erlang.program.fun_table (remaining + 1) (GridCodecProofs.wireBytes wire) = _
          have exception := GridCodecProofs.argumentError_message remaining
          have size := GridCodecProofs.byteSize_wireBytes wire
          have literal8 :
              Elixir.GridCodec.Types.String.lynx_literal_arfndoop =
                GridCodecProofs.wireBytes [73, 110, 115, 117, 102, 102, 105, 99, 105, 101, 110, 116, 32, 100, 97, 116, 97, 32, 102, 111, 114, 32, 115, 116, 114, 105, 110, 103, 56, 32, 104, 101, 97, 100, 101, 114] := rfl
          have literal16 :
              Elixir.GridCodec.Types.String.lynx_literal_qqqy4t2p =
                GridCodecProofs.wireBytes [73, 110, 115, 117, 102, 102, 105, 99, 105, 101, 110, 116, 32, 100, 97, 116, 97, 32, 102, 111, 114, 32, 115, 116, 114, 105, 110, 103, 49, 54, 32, 104, 101, 97, 100, 101, 114] := rfl
          have literal32 :
              Elixir.GridCodec.Types.String.lynx_literal_tqbowbsl =
                GridCodecProofs.wireBytes [73, 110, 115, 117, 102, 102, 105, 99, 105, 101, 110, 116, 32, 100, 97, 116, 97, 32, 102, 111, 114, 32, 115, 116, 114, 105, 110, 103, 51, 50, 32, 104, 101, 97, 100, 101, 114] := rfl
          by_cases below1 : (wire.length : Int) < 1 <;>
            by_cases below2 : (wire.length : Int) < 2
          all_goals try omega
          all_goals
            have no8 (h : (wire.length : Int) < 1) := cannotRead 8 false (by omega)
            have no16 (h : (wire.length : Int) < 2) := cannotRead 16 true (by omega)
            simp [Lynx.apply_eq, «string_readers_reject_every_short_prefix:ensures/1»,
              «observed_short_headers/1», «short_header_outcome/3», «decode_outcome/2», «short_header_reference/1»,
              Elixir.GridCodec.Types.String.«decode/1», Elixir.GridCodec.Types.String.«decode8/1»,
              Elixir.GridCodec.Types.String.«decode16/1», Elixir.GridCodec.Types.String.«decode32/1»,
              Elixir.GridCodec.Types.String8.«decode/1», Elixir.GridCodec.Types.String16.«decode/1»,
              Elixir.GridCodec.Types.String32.«decode/1», below1, below2, below4, size, no8, no16, no32,
              literal8, literal16, literal32, exception, ↓GridCodecProofs.argumentError_keys, GridCodecProofs.argumentErrorBindings,
              Bind.bind, Except.bind, Pure.pure, Except.pure,
              Lynx.Term.Bitstring.extract, Lynx.Except.tryWith, Lynx.Exception.classTerm, Lynx.Exception.reason,
              Lynx.Term.getMapKeys, Erlang.erlang.«=:=/2»]
            <;> simp [GridCodecProofs.wireBytes, lynx_literal_y3ar7qmh,
              lynx_literal_aspv6p7v, lynx_literal_3co6jawq]
      · simp [aligned] at requires
      """

    law string8_rejects_every_truncated_payload(bytes),
      requires: is_binary(bytes) and byte_size(bytes) >= 1 and truncated8?(bytes),
      ensures: observed8(bytes) === expected8(bytes),
      proof: ~LEAN"""
      cases bytes <;>
        simp [«string8_rejects_every_truncated_payload:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      · subst last
        have enough : (1 : Int) ≤ storage.size := by
          simpa [Erlang.erlang.«byte_size/1»] using requires.1
        rcases storage with ⟨⟨wire⟩⟩
        rcases wire with _ | ⟨a, body⟩
        all_goals try simp [ByteArray.size] at enough
        let length : Int := (a.toNat : Int)
        have readByte (byte : UInt8) (tail : List UInt8) :
            Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
              (.integer 8) 1 false false = some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
          Lynx.Term.Bitstring.matchInteger_byte byte tail _
        have incomplete := requires.2
        change «truncated8?/1» (GridCodecProofs.wireBytes (a :: body)) = _ at incomplete
        have bodySize := GridCodecProofs.byteSize_wireBytes body
        have short : (body.length : Int) < length := by
          simpa [«truncated8?/1», readByte, GridCodecProofs.matchTail_wireBytes,
            Lynx.Term.Bitstring.extract_some, bodySize, Lynx.Term.true, Lynx.Term.false, length] using incomplete
        have nonnegative : 0 ≤ length := by omega
        have cannotRead : Lynx.Term.Bitstring.matchBinary (GridCodecProofs.wireBytes body) (.integer length) 8 = none := by
          have unavailable : ¬ length.toNat * 8 ≤ body.length * 8 := by omega
          simp [Lynx.Term.Bitstring.matchBinary_eq_bitwise, GridCodecProofs.wireBytes, GridCodecProofs.aligned_bit_length,
            ByteArray.size, unavailable, nonnegative]
        refine ⟨1, fun depth enough => ?_⟩
        cases depth with
        | zero => omega
        | succ remaining =>
          change Lynx.apply «string8_rejects_every_truncated_payload:ensures/1»
            Erlang.program.fun_table (remaining + 1) (GridCodecProofs.wireBytes (a :: body)) = _
          have exception := GridCodecProofs.argumentError_message remaining
          have diagnosticPrefix :
              Lynx.Term.Bitstring.integerSegment (.integer 142652992185204908811670776954010380885243100000545159993630999586462051617862890906656) (.integer 288) 1 false =
                .ok (GridCodecProofs.wireBytes [73, 110, 115, 117, 102, 102, 105, 99, 105, 101, 110, 116, 32, 100, 97, 116, 97, 32, 102, 111, 114, 32, 115, 116, 114, 105, 110, 103, 56, 58, 32, 110, 101, 101, 100, 32]) := by cbv
          have diagnosticMiddle :
              Lynx.Term.Bitstring.integerSegment (.integer 10022568598082250773531423776) (.integer 96) 1 false =
                .ok (GridCodecProofs.wireBytes [32, 98, 121, 116, 101, 115, 44, 32, 103, 111, 116, 32]) := by cbv
          dsimp only [length] at short cannotRead
          have readPrefix := readByte a body
          cases measured : a.toNat with
          | zero =>
            simp [measured] at short
            omega
          | succ n =>
            have integerLength : (a.toNat : Int) = Int.ofNat n.succ := congrArg Int.ofNat measured
            rw [integerLength] at readPrefix short cannotRead
            have asAdd : Int.ofNat n.succ = (n : Int) + 1 := rfl
            rw [asAdd] at cannotRead short
            simp only [Lynx.apply_eq, «string8_rejects_every_truncated_payload:ensures/1»,
              «observed8/1», «decode_outcome/2», Elixir.GridCodec.Types.String.«decode8/1»,
              Elixir.GridCodec.Types.String8.«decode/1», readPrefix, Lynx.Term.Bitstring.extract_some,
              GridCodecProofs.matchTail_wireBytes, GridCodecProofs.matchBitTail_wireBytes]
            simp [«expected8/1», readPrefix,
              cannotRead, short, bodySize, GridCodecProofs.matchTail_wireBytes,
              Lynx.Term.Bitstring.extract_some,
              GridCodecProofs.interpolateInt, GridCodecProofs.integer_to_binary_bytes,
              GridCodecProofs.binarySegment_wireBytes, GridCodecProofs.append_wireBytes,
              diagnosticPrefix, diagnosticMiddle, exception, ↓GridCodecProofs.argumentError_keys, GridCodecProofs.argumentErrorBindings,
              Bind.bind, Except.bind, Pure.pure, Except.pure, Lynx.Except.tryWith,
              Lynx.Exception.classTerm, Lynx.Exception.reason, Lynx.Term.getMapKeys, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """

    law string16_rejects_every_truncated_payload(bytes),
      requires: is_binary(bytes) and byte_size(bytes) >= 2 and truncated16?(bytes),
      ensures: observed16(bytes) === expected16(bytes),
      proof: ~LEAN"""
      cases bytes <;>
        simp [«string16_rejects_every_truncated_payload:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      · subst last
        have enough : (2 : Int) ≤ storage.size := by
          simpa [Erlang.erlang.«byte_size/1»] using requires.1
        rcases storage with ⟨⟨wire⟩⟩
        rcases wire with _ | ⟨a, _ | ⟨b, body⟩⟩
        all_goals try simp [ByteArray.size] at enough
        let length : Int := (a.toNat : Int) + 256 * b.toNat
        have readByte (byte : UInt8) (tail : List UInt8) :
            Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
              (.integer 8) 1 false false = some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
          Lynx.Term.Bitstring.matchInteger_byte byte tail _
        have incomplete := requires.2
        change «truncated16?/1» (GridCodecProofs.wireBytes (a :: b :: body)) = _ at incomplete
        have bodySize := GridCodecProofs.byteSize_wireBytes body
        have short : (body.length : Int) < length := by
          simpa [«truncated16?/1», readByte, GridCodecProofs.matchTail_wireBytes,
            Lynx.Term.Bitstring.extract_some, bodySize, Lynx.Term.true, Lynx.Term.false, length] using incomplete
        have nonzero : length ≠ 0 := by omega
        have nonnegative : 0 ≤ length := by omega
        have cannotRead : Lynx.Term.Bitstring.matchBinary (GridCodecProofs.wireBytes body) (.integer length) 8 = none := by
          have unavailable : ¬ length.toNat * 8 ≤ body.length * 8 := by omega
          simp [Lynx.Term.Bitstring.matchBinary_eq_bitwise, GridCodecProofs.wireBytes, GridCodecProofs.aligned_bit_length,
            ByteArray.size, unavailable, nonnegative]
        refine ⟨1, fun depth enough => ?_⟩
        cases depth with
        | zero => omega
        | succ remaining =>
          change Lynx.apply «string16_rejects_every_truncated_payload:ensures/1»
            Erlang.program.fun_table (remaining + 1) (GridCodecProofs.wireBytes (a :: b :: body)) = _
          have exception := GridCodecProofs.argumentError_message remaining
          have diagnosticPrefix :
              Lynx.Term.Bitstring.integerSegment (.integer 36519165999412456655787718900226657506622233600139560958369535894134155805966634095830048) (.integer 296) 1 false =
                .ok (GridCodecProofs.wireBytes [73, 110, 115, 117, 102, 102, 105, 99, 105, 101, 110, 116, 32, 100, 97, 116, 97, 32, 102, 111, 114, 32, 115, 116, 114, 105, 110, 103, 49, 54, 58, 32, 110, 101, 101, 100, 32]) := by cbv
          have diagnosticMiddle :
              Lynx.Term.Bitstring.integerSegment (.integer 10022568598082250773531423776) (.integer 96) 1 false =
                .ok (GridCodecProofs.wireBytes [32, 98, 121, 116, 101, 115, 44, 32, 103, 111, 116, 32]) := by cbv
          dsimp only [length] at short nonzero cannotRead
          simp [Lynx.apply_eq, «string16_rejects_every_truncated_payload:ensures/1»,
            «observed16/1», «expected16/1», «decode_outcome/2»,
            Elixir.GridCodec.Types.String.«decode16/1»,
            Elixir.GridCodec.Types.String.«decode/1»,
            Elixir.GridCodec.Types.String16.«decode/1», readByte, GridCodecProofs.matchInteger_wireLE16, 
            cannotRead, nonzero, short, bodySize, GridCodecProofs.matchTail_wireBytes,
            GridCodecProofs.matchBitTail_wireBytes, Lynx.Term.Bitstring.extract_some,
            GridCodecProofs.interpolateInt, GridCodecProofs.integer_to_binary_bytes,
            GridCodecProofs.binarySegment_wireBytes, GridCodecProofs.append_wireBytes,
            diagnosticPrefix, diagnosticMiddle, exception, ↓GridCodecProofs.argumentError_keys, GridCodecProofs.argumentErrorBindings,
            Bind.bind, Except.bind, Pure.pure, Except.pure, Lynx.Except.tryWith,
            Lynx.Exception.classTerm, Lynx.Exception.reason, Lynx.Term.getMapKeys, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """

    law string32_rejects_every_truncated_payload(bytes),
      requires: is_binary(bytes) and byte_size(bytes) >= 4 and truncated32?(bytes),
      ensures: observed32(bytes) === expected32(bytes),
      proof: ~LEAN"""
      cases bytes <;>
        simp [«string32_rejects_every_truncated_payload:requires/1», Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      · subst last
        have enough : (4 : Int) ≤ storage.size := by
          simpa [Erlang.erlang.«byte_size/1»] using requires.1
        rcases storage with ⟨⟨wire⟩⟩
        rcases wire with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | ⟨d, body⟩⟩⟩⟩
        all_goals try simp [ByteArray.size] at enough
        let length : Int := (a.toNat : Int) + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat
        have readByte (byte : UInt8) (tail : List UInt8) :
            Lynx.Term.Bitstring.matchInteger (GridCodecProofs.wireBytes (byte :: tail))
              (.integer 8) 1 false false = some (.integer byte.toNat, GridCodecProofs.wireBytes tail) :=
          Lynx.Term.Bitstring.matchInteger_byte byte tail _
        have incomplete := requires.2
        change «truncated32?/1» (GridCodecProofs.wireBytes (a :: b :: c :: d :: body)) = _ at incomplete
        have bodySize := GridCodecProofs.byteSize_wireBytes body
        have short : (body.length : Int) < length := by
          simpa [«truncated32?/1», readByte, GridCodecProofs.matchTail_wireBytes,
            Lynx.Term.Bitstring.extract_some, bodySize, Lynx.Term.true, Lynx.Term.false, length] using incomplete
        have nonzero : length ≠ 0 := by omega
        have nonnegative : 0 ≤ length := by omega
        have cannotRead : Lynx.Term.Bitstring.matchBinary (GridCodecProofs.wireBytes body) (.integer length) 8 = none := by
          have unavailable : ¬ length.toNat * 8 ≤ body.length * 8 := by omega
          simp [Lynx.Term.Bitstring.matchBinary_eq_bitwise, GridCodecProofs.wireBytes, GridCodecProofs.aligned_bit_length,
            ByteArray.size, unavailable, nonnegative]
        refine ⟨1, fun depth enough => ?_⟩
        cases depth with
        | zero => omega
        | succ remaining =>
          change Lynx.apply «string32_rejects_every_truncated_payload:ensures/1»
            Erlang.program.fun_table (remaining + 1) (GridCodecProofs.wireBytes (a :: b :: c :: d :: body)) = _
          have exception := GridCodecProofs.argumentError_message remaining
          have diagnosticPrefix :
              Lynx.Term.Bitstring.integerSegment (.integer 36519165999412456655787718900226657506622233600139560958369535894134192411224405363221536) (.integer 296) 1 false =
                .ok (GridCodecProofs.wireBytes [73, 110, 115, 117, 102, 102, 105, 99, 105, 101, 110, 116, 32, 100, 97, 116, 97, 32, 102, 111, 114, 32, 115, 116, 114, 105, 110, 103, 51, 50, 58, 32, 110, 101, 101, 100, 32]) := by cbv
          have diagnosticMiddle :
              Lynx.Term.Bitstring.integerSegment (.integer 10022568598082250773531423776) (.integer 96) 1 false =
                .ok (GridCodecProofs.wireBytes [32, 98, 121, 116, 101, 115, 44, 32, 103, 111, 116, 32]) := by cbv
          dsimp only [length] at short nonzero cannotRead
          simp [Lynx.apply_eq, «string32_rejects_every_truncated_payload:ensures/1»,
            «observed32/1», «expected32/1», «decode_outcome/2»,
            Elixir.GridCodec.Types.String.«decode32/1»,
            Elixir.GridCodec.Types.String32.«decode/1», readByte, GridCodecProofs.matchInteger_wireLE32, 
            cannotRead, nonzero, short, bodySize, GridCodecProofs.matchTail_wireBytes,
            GridCodecProofs.matchBitTail_wireBytes, Lynx.Term.Bitstring.extract_some,
            GridCodecProofs.interpolateInt, GridCodecProofs.integer_to_binary_bytes,
            GridCodecProofs.binarySegment_wireBytes, GridCodecProofs.append_wireBytes,
            diagnosticPrefix, diagnosticMiddle, exception, ↓GridCodecProofs.argumentError_keys, GridCodecProofs.argumentErrorBindings,
            Bind.bind, Except.bind, Pure.pure, Except.pure, Lynx.Except.tryWith,
            Lynx.Exception.classTerm, Lynx.Exception.reason, Lynx.Term.getMapKeys, Erlang.erlang.«=:=/2»]
      · simp [aligned] at requires
      """
  end
end
