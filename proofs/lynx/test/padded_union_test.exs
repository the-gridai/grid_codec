defmodule GridCodec.Lynx.PaddedUnionTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Batch.PaddedUnion

  @specs [{1, GridCodec.Lynx.OctetRecord, 2}, {2, GridCodec.Lynx.OrderedOctets, 2}]

  # Stand-in entry decoders: the batch layer only routes payloads to them.
  defmodule First do
    use Lynx.Recorder

    defstruct [:payload]

    def decode(payload, header: false), do: {:ok, %{first: payload}}
    def encode(%__MODULE__{payload: payload}, header: false), do: {:ok, payload}
  end

  defmodule Second do
    use Lynx.Recorder

    defstruct [:payload]

    def decode(payload, header: false), do: {:ok, %{second: payload}}
    def encode(%__MODULE__{payload: payload}, header: false), do: {:ok, payload}
  end

  @access_tags %{1 => {1, First, 1}, 2 => {2, Second, 3}}
  @access_specs [{1, First, 1}, {2, Second, 3}]

  # Entries of the two stand-in types with binary payloads. The writer pads each
  # envelope by the declared block lengths, whatever payload the encoder returns.
  def entries?([]), do: true
  def entries?([%First{payload: payload} | rest]) when is_binary(payload), do: entries?(rest)
  def entries?([%Second{payload: payload} | rest]) when is_binary(payload), do: entries?(rest)
  def entries?(_), do: false

  # Each envelope: seq, tag, payload, zero padding to the 3-byte largest block.
  def frames([], _seq), do: <<>>

  def frames([%First{payload: payload} | rest], seq),
    do: <<seq::little-32, 1, payload::binary, 0, 0, frames(rest, seq + 1)::binary>>

  def frames([%Second{payload: payload} | rest], seq),
    do: <<seq::little-32, 2, payload::binary, frames(rest, seq + 1)::binary>>

  def encoded(entries), do: PaddedUnion.encode(entries, @access_specs)

  def batch(binary, count, size) do
    %PaddedUnion{
      binary: binary,
      num_entries: count,
      envelope_size: size,
      max_block_length: size - 5,
      type_specs: [{1, First, 1}, {2, Second, 3}],
      tag_to_spec: @access_tags
    }
  end

  def entry_tag(binary, size, index) do
    offset = 4 + index * size + 4
    <<_::binary-size(^offset), tag, _::binary>> = binary
    tag
  end

  # A decoded batch whose envelopes hold the largest block, an in-range index
  # and a known tag at that envelope.
  def readable?(binary, count, size, index) do
    is_binary(binary) and is_integer(count) and is_integer(size) and is_integer(index) and
      size >= 8 and index >= 0 and index < count and 4 + count * size <= byte_size(binary) and
      (entry_tag(binary, size, index) === 1 or entry_tag(binary, size, index) === 2)
  end

  # The envelope at `index`, read directly from the wire: seq, tag and the
  # tag's block length of payload, routed to that tag's decoder.
  def entry_reference(binary, size, index) do
    offset = 4 + index * size

    <<_::binary-size(^offset), seq::little-32, tag, first, rest::binary-size(2), _::binary>> =
      binary

    case tag do
      1 -> {:ok, {seq, 1, %{first: <<first>>}}}
      2 -> {:ok, {seq, 2, %{second: <<first, rest::binary>>}}}
    end
  end

  def decode(binary), do: PaddedUnion.decode(binary, @specs)

  # The header contract, read byte by byte: a 4-byte header holding the
  # little-endian envelope size and entry count, an envelope of at least the
  # 5-byte seq and tag overhead, and a body holding every envelope.
  def header_outcome(binary) when byte_size(binary) < 4,
    do: {:error, {:insufficient_data, byte_size(binary), 4}}

  def header_outcome(<<size_low, size_high, count_low, count_high, _::binary>> = binary) do
    size = size_low + 256 * size_high
    count = count_low + 256 * count_high
    needed = 4 + count * size

    cond do
      size < 5 -> {:error, {:invalid_envelope_size, size, 5}}
      byte_size(binary) < needed -> {:error, {:insufficient_data, byte_size(binary), needed}}
      true -> {:ok, size, count}
    end
  end

  def decoded?(binary, batch) do
    tags = %{1 => {1, GridCodec.Lynx.OctetRecord, 2}, 2 => {2, GridCodec.Lynx.OrderedOctets, 2}}

    header_outcome(binary) === {:ok, batch.envelope_size, PaddedUnion.count(batch)} and
      batch.binary === binary and batch.max_block_length === batch.envelope_size - 5 and
      batch.type_specs === @specs and batch.tag_to_spec === tags
  end

  test "padded union decoding follows the header on the BEAM" do
    for binary <- [
          <<>>,
          <<1, 2, 3>>,
          <<4, 0, 0, 0>>,
          <<5, 0, 1, 0, 1, 2>>,
          <<5, 0, 1, 0, 1, 2, 3, 4, 5>>
        ] do
      case decode(binary) do
        {:ok, batch} -> assert decoded?(binary, batch)
        other -> assert other == header_outcome(binary)
      end
    end
  end

  test "padded union writes envelopes on the BEAM" do
    entries = [%First{payload: <<7>>}, %Second{payload: <<1, 2, 3>>}, %First{payload: <<9>>}]
    assert entries?(entries)
    assert encoded(entries) == {:ok, <<8::little-16, 3::little-16, frames(entries, 0)::binary>>}
    assert encoded([]) == {:ok, <<8, 0, 0, 0>>}
  end

  test "padded union reads envelopes on the BEAM" do
    binary =
      <<8::little-16, 2::little-16, 7::little-32, 1, 9, 0, 0, 8::little-32, 2, 5, 6, 7, 99>>

    for index <- [0, 1] do
      assert readable?(binary, 2, 8, index)
      assert PaddedUnion.get(batch(binary, 2, 8), index) == entry_reference(binary, 8, index)
    end
  end

  laws "padded union", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("padded_union_lean")
    cutoff_impls(Enumerable, except: [List])
    cutoff &Enum.EmptyError.exception/1
    cutoff &Kernel.inspect/1
    cutoff &String.Chars.to_string/1
    cutoff &Macro.classify_atom/1
    cutoff &Enumerable.reduce/3
    cutoff &:lists.seq/3
    cutoff &Enum.reduce_range/5
    cutoff &Enum.map_range/4
    cutoff &Map.do_map/2
    cutoff &Range.size/1

    dynamic(&First.decode/2)
    dynamic(&Second.decode/2)

    dynamic(&First.encode/2)
    dynamic(&Second.encode/2)

    law encode_writes_each_entry_in_order(entries),
      requires: entries?(entries) and length(entries) <= 65_535,
      ensures:
        encoded(entries) ===
          {:ok, <<8::little-16, length(entries)::little-16, frames(entries, 0)::binary>>},
      proof: ~LEAN"""
      simp only [«encode_writes_each_entry_in_order:requires/1», Lynx.Except.andAlso] at requires
      cases accepted : «entries?/1» entries with
      | error _ => simp [accepted] at requires
      | ok v =>
        rw [accepted] at requires
        simp only [bind, Except.bind] at requires
        split at requires
        · refine ⟨41, fun depth deep => ?_⟩
          obtain ⟨k, rfl⟩ : ∃ k, depth = k + 40 + 1 := ⟨depth - 41, by omega⟩
          obtain ⟨M, hM, first, second⟩ := GridCodecProofs.PaddedUnion.writerTags k
          have blocks := GridCodecProofs.PaddedUnion.writerBlocks k
          have largest := GridCodecProofs.PaddedUnion.writerLargest k
          obtain ⟨fs, last, n, mapped, framed, len, isList⟩ :=
            GridCodecProofs.PaddedUnion.walk (k + 40) M first second entries 0 accepted
          obtain ⟨c, count⟩ := GridCodecProofs.PaddedUnion.integerSegmentBytes n 16 true (by decide)
          rw [len] at requires
          have small : ¬ (65535 < (n : Int)) := by
            simp at requires
            omega
          replace count : Lynx.Term.Bitstring.integerSegment (.integer n) (.integer 16) 1 true =
              .ok (GridCodecProofs.wireBytes c) := count
          simp only [GridCodecProofs.PaddedUnion.writerSpecs, GridCodecProofs.PaddedUnion.D]
            at hM blocks largest
          simp only [GridCodecProofs.PaddedUnion.closure, GridCodecProofs.PaddedUnion.D] at mapped
          change Lynx.sequential («encode_writes_each_entry_in_order:ensures/1»
            (Lynx.Dispatcher.ofTable Erlang.program.fun_table (k + 40 + 1)) entries) = _
          simp [«encode_writes_each_entry_in_order:ensures/1», «encoded/1»,
            Elixir.GridCodec.Batch.PaddedUnion.«encode/2», hM, blocks, largest,
            Elixir.Enum.«map_reduce/3», isList, mapped, len, framed, count, small,
            GridCodecProofs.PaddedUnion.headerSize, GridCodecProofs.PaddedUnion.appendWire,
            GridCodecProofs.PaddedUnion.binaryWire, GridCodecProofs.PaddedUnion.iolistHeader,
            Erlang.erlang.«=:=/2_self»]
          simp only [Except.bind, GridCodecProofs.PaddedUnion.appendWire]
          simp [GridCodecProofs.PaddedUnion.iolistHeader, Erlang.erlang.«=:=/2_self»]
        · simp at requires
        · simp at requires
      """

    law get_reads_the_indexed_envelope(binary, count, size, index),
      requires: readable?(binary, count, size, index),
      ensures:
        PaddedUnion.get(batch(binary, count, size), index) ===
          entry_reference(binary, size, index),
      proof: ~LEAN"""
      cases binary <;> simp [«get_reads_the_indexed_envelope:requires/4», «readable?/4»,
        Erlang.erlang.«is_binary/1»] at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨bytes⟩⟩
      cases count <;> simp [Erlang.erlang.«is_integer/1»] at requires
      rename_i n
      cases size <;> simp [Erlang.erlang.«is_integer/1»] at requires
      rename_i s
      cases index <;> simp [Erlang.erlang.«is_integer/1»] at requires
      rename_i i
      have wire : Lynx.Term.bitstring ⟨⟨bytes⟩⟩ 0 valid = GridCodecProofs.wireBytes bytes := rfl
      rw [wire] at requires
      simp [GridCodecProofs.byteSize_wireBytes] at requires
      obtain ⟨⟨⟨⟨wide, lo⟩, below⟩, room⟩, tagged⟩ := requires
      obtain ⟨s, rfl⟩ := Int.eq_ofNat_of_zero_le (by omega : (0 : Int) ≤ s)
      obtain ⟨i, rfl⟩ := Int.eq_ofNat_of_zero_le lo
      obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le (by omega : (0 : Int) ≤ n)
      have room' : 4 + n * s ≤ bytes.length := by exact_mod_cast room
      have fits : 4 + i * s + s ≤ bytes.length := by
        have grow := Nat.mul_le_mul_right s (show i + 1 ≤ n by omega)
        rw [Nat.add_one_mul] at grow
        omega
      obtain ⟨q0, q1, q2, q3, t, p1, p2, p3, more, envelope, spare⟩ :=
        GridCodecProofs.PaddedUnion.envelopeBytes bytes (4 + i * s) s (by omega) fits
      rw [GridCodecProofs.PaddedUnion.entryTag bytes s i q0 q1 q2 q3 t _ envelope] at tagged
      simp at tagged
      have cast : ((4 + i * s : Nat) : Int) = 4 + (i : Int) * s := by
        rw [Int.natCast_add, Int.natCast_mul]
        rfl
      have part := GridCodecProofs.binaryPart_wireBytes bytes (4 + i * s) s fits
      have skipped := GridCodecProofs.matchBinary_wireBytes bytes (4 + i * s) (by omega)
      have slice : (q0 :: q1 :: q2 :: q3 :: t :: p1 :: p2 :: p3 :: more).take s =
          q0 :: q1 :: q2 :: q3 :: t :: p1 :: p2 :: p3 :: more.take (s - 8) := by
        obtain ⟨r, rfl⟩ : ∃ r, s = r + 8 := ⟨s - 8, by omega⟩
        simp
      rw [envelope, slice, cast] at part
      rw [envelope, cast] at skipped
      have seqFull := GridCodecProofs.matchInteger_wireLE32 q0 q1 q2 q3 (t :: p1 :: p2 :: p3 :: more)
      have seqSlice := GridCodecProofs.matchInteger_wireLE32 q0 q1 q2 q3
        (t :: p1 :: p2 :: p3 :: more.take (s - 8))
      have tagFull := GridCodecProofs.PaddedUnion.byteOfWire t (p1 :: p2 :: p3 :: more)
      have tagSlice := GridCodecProofs.PaddedUnion.byteOfWire t (p1 :: p2 :: p3 :: more.take (s - 8))
      have firstByte := GridCodecProofs.PaddedUnion.byteOfWire p1 (p2 :: p3 :: more)
      have pair := GridCodecProofs.matchBinary_wireBytes (p2 :: p3 :: more) 2 (by simp)
      simp only [List.take_succ_cons, List.take_zero, List.drop_succ_cons, List.drop_zero] at pair
      have one := GridCodecProofs.binaryPart_wireBytes (p1 :: p2 :: p3 :: more.take (s - 8)) 0 1 (by simp)
      have three := GridCodecProofs.binaryPart_wireBytes (p1 :: p2 :: p3 :: more.take (s - 8)) 0 3 (by simp)
      simp only [List.drop_zero, List.take_succ_cons, List.take_zero, Int.cast_ofNat_Int] at one three
      simp only [Int.cast_ofNat_Int] at pair
      refine ⟨0, fun depth _ => ?_⟩
      change «get_reads_the_indexed_envelope:ensures/4»
        (Lynx.Dispatcher.ofTable Erlang.program.fun_table depth) (GridCodecProofs.wireBytes bytes)
        (.integer n) (.integer s) (.integer i) = _
      have nonneg : ¬ ((i : Int) < 0) := by omega
      have inRange : ¬ ((n : Int) ≤ i) := by omega
      -- The payload area after seq and tag holds at least 3 bytes, so neither
      -- block length (1 or 3) reads past the envelope.
      have roomy : ∀ bl : Int, bl ≤ 3 → ¬ ((min (s - 8) more.length : Nat) + 1 + 1 + 1 < bl) := by
        intro bl le
        omega
      by_cases tag : (t.toNat : Int) = 1
      · simp [«get_reads_the_indexed_envelope:ensures/4», «batch/3», «entry_reference/3»,
          Elixir.GridCodec.Batch.PaddedUnion.«get/2», Lynx.Term.getMapKeys, part, skipped,
          seqFull, seqSlice, tagFull, tagSlice, firstByte, pair, one, tag,
          GridCodecProofs.matchTail_wireBytes, GridCodecProofs.PaddedUnion.callFirst, nonneg, inRange,
          Erlang.erlang.«map_get/2», Erlang.maps.«find/2», GridCodecProofs.byteSize_wireBytes,
          GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil, Lynx.Term.compareExact_eq_integer,
          roomy, Erlang.erlang.«and/2», Lynx.Term.Bitstring.integerSegment_byte, Erlang.erlang.«=:=/2_self»]
        first
          | rw [GridCodecProofs.PaddedUnion.callFirst]
          | rw [GridCodecProofs.PaddedUnion.callSecond]
        simp [GridCodecProofs.wireBytes, Lynx.Term.Bitstring.binarySegment_aligned,
          Lynx.Term.Bitstring.append_bytes, Except.bind, Erlang.erlang.«=:=/2_self»]
      · have tag := tagged tag
        simp [«get_reads_the_indexed_envelope:ensures/4», «batch/3», «entry_reference/3»,
          Elixir.GridCodec.Batch.PaddedUnion.«get/2», Lynx.Term.getMapKeys, part, skipped,
          seqFull, seqSlice, tagFull, tagSlice, firstByte, pair, three, tag,
          GridCodecProofs.matchTail_wireBytes, GridCodecProofs.PaddedUnion.callSecond, nonneg, inRange,
          Erlang.erlang.«map_get/2», Erlang.maps.«find/2», GridCodecProofs.byteSize_wireBytes,
          GridCodecProofs.lookup_cons, GridCodecProofs.lookup_nil, Lynx.Term.compareExact_eq_integer,
          roomy, Erlang.erlang.«and/2», Lynx.Term.Bitstring.integerSegment_byte, Erlang.erlang.«=:=/2_self»]
        first
          | rw [GridCodecProofs.PaddedUnion.callFirst]
          | rw [GridCodecProofs.PaddedUnion.callSecond]
        simp [GridCodecProofs.wireBytes, Lynx.Term.Bitstring.binarySegment_aligned,
          Lynx.Term.Bitstring.append_bytes, Except.bind, Erlang.erlang.«=:=/2_self»]
      """

    law decode_follows_the_header(binary),
      requires: is_binary(binary),
      ensures:
        (case decode(binary) do
           {:ok, batch} -> decoded?(binary, batch)
           other -> other === header_outcome(binary)
         end),
      proof: ~LEAN"""
      cases binary <;> simp [«decode_follows_the_header:requires/1», Erlang.erlang.«is_binary/1»]
        at requires
      rename_i storage last valid
      by_cases aligned : last = 0
      case neg => simp [aligned] at requires
      subst last
      rcases storage with ⟨⟨bytes⟩⟩
      refine ⟨40, fun depth deep => ?_⟩
      obtain ⟨k, rfl⟩ : ∃ k, depth = k + 40 := ⟨depth - 40, by omega⟩
      obtain ⟨m, hm, same⟩ := GridCodecProofs.PaddedUnion.tags k
      change «decode_follows_the_header:ensures/1»
        (Lynx.Dispatcher.ofTable Erlang.program.fun_table (k + 40)) (GridCodecProofs.wireBytes bytes) = _
      match bytes with
      | [] => rfl
      | [a] => rfl
      | [a, b] => rfl
      | [a, b, c] => rfl
      | a :: b :: c :: d :: rest =>
        have size := GridCodecProofs.matchInteger_wireLE16 a b (c :: d :: rest)
        have count := GridCodecProofs.matchInteger_wireLE16 c d rest
        have b1 := GridCodecProofs.PaddedUnion.byteOfWire a (b :: c :: d :: rest)
        have b2 := GridCodecProofs.PaddedUnion.byteOfWire b (c :: d :: rest)
        have b3 := GridCodecProofs.PaddedUnion.byteOfWire c (d :: rest)
        have b4 := GridCodecProofs.PaddedUnion.byteOfWire d rest
        simp only [«decode_follows_the_header:ensures/1», «decode/1», «header_outcome/1»,
          Elixir.GridCodec.Batch.PaddedUnion.«decode/2», GridCodecProofs.byteSize_wireBytes,
          size, count, b1, b2, b3, b4, GridCodecProofs.matchTail_wireBytes,
          Lynx.Term.Bitstring.extract_some, Lynx.Except.ok_bind]
        have long : ¬ ((rest.length : Int) + 1 + 1 + 1 + 1 < 4) := by omega
        simp only [GridCodecProofs.PaddedUnion.specs] at hm
        by_cases small : (a.toNat : Int) + 256 * b.toNat < 5
        · simp [long, small, Erlang.erlang.«=:=/2_self»]
        · by_cases short : (rest.length : Int) + 1 + 1 + 1 + 1 <
              4 + ((c.toNat : Int) + 256 * d.toNat) * (a.toNat + 256 * b.toNat)
          · simp [long, small, short, Erlang.erlang.«=:=/2_self»]
          · simp [long, small, short, hm, same, «decoded?/2»,
              Elixir.GridCodec.Batch.PaddedUnion.«count/1», Lynx.Term.getMapKeys, «header_outcome/1»,
              GridCodecProofs.byteSize_wireBytes, b1, b2, b3, b4, GridCodecProofs.matchTail_wireBytes,
              Erlang.erlang.«=:=/2_self»]
      """
  end
end
