defmodule GridCodec.GroupTest do
  use ExUnit.Case
  use ExUnitProperties

  alias GridCodec.Generators
  alias GridCodec.Group

  defmodule ByteGroup do
    use GridCodec.Struct, doc_examples: false

    defcodec do
      group :entries, of: :u8
    end
  end

  defmodule WideEntryBytes do
    use GridCodec.Types.CharArray, length: 65_536
  end

  defmodule WideInlineGroup do
    use GridCodec.Struct, doc_examples: false

    defcodec do
      group :entries do
        field :bytes, WideEntryBytes
      end
    end
  end

  def encode_entry(%{price: price, qty: qty}) do
    <<price::little-64, qty::little-32>>
  end

  def decode_entry(<<price::little-64, qty::little-32>>) do
    {:ok, %{price: price, qty: qty}}
  end

  defp waiting_group(owner, ready) do
    {:ok, group} =
      Group.parse(<<1::little-16, 1::little-16, 7>>, fn <<value>> ->
        send(owner, {ready, :first, self()})

        receive do
          ^ready -> {:ok, %{value: value}}
        after
          5_000 -> exit(:test_timeout)
        end
      end)

    group
  end

  describe "to_lists_parallel/2" do
    test "keeps input order when the second worker finishes first" do
      owner = self()
      ready = make_ref()
      first = waiting_group(owner, ready)

      {:ok, second} =
        Group.parse(<<1::little-16, 1::little-16, 8>>, fn <<value>> ->
          send(owner, {ready, :second, self()})
          {:ok, %{value: value}}
        end)

      task = Task.async(fn -> Group.to_lists_parallel([first, second], threshold: 0) end)

      assert_receive {^ready, :first, first_worker}, 1_000
      assert_receive {^ready, :second, second_worker}, 1_000
      monitor = Process.monitor(second_worker)
      assert_receive {:DOWN, ^monitor, :process, ^second_worker, _reason}, 1_000
      send(first_worker, ready)

      assert Task.await(task, 1_000) == [[%{value: 7}], [%{value: 8}]]
    end

    test "propagates a later decoder's failure while handling late replies" do
      owner = self()
      ready = make_ref()
      first = waiting_group(owner, ready)

      {:ok, second} =
        Group.parse(<<1::little-16, 1::little-16, 8>>, fn _ -> {:error, :bad_entry} end)

      task =
        Task.async(fn ->
          send(self(), {ready, :unrelated})

          try do
            Group.to_lists_parallel([first, second], threshold: 0)
          rescue
            error in MatchError -> send(owner, {ready, error.term, __STACKTRACE__})
          end

          receive do
            ^ready -> Process.info(self(), :messages)
          end
        end)

      assert_receive {^ready, :first, first_worker}, 1_000
      assert_receive {^ready, {:error, :bad_entry}, stacktrace}, 1_000
      assert {Group, :decode_all_sequential, 4, _location} = hd(stacktrace)

      monitor = Process.monitor(first_worker)
      send(first_worker, ready)
      assert_receive {:DOWN, ^monitor, :process, ^first_worker, :normal}, 1_000
      send(task.pid, ready)

      assert Task.await(task, 1_000) == {:messages, [{ready, :unrelated}]}
    end

    test "propagates a worker exit without a reply" do
      ready = make_ref()
      group = waiting_group(self(), ready)
      task = Task.async(fn -> catch_exit(Group.to_lists_parallel([group], threshold: 0)) end)

      assert_receive {^ready, :first, worker}, 1_000
      Process.exit(worker, :kill)
      assert Task.await(task, 1_000) == :killed
    end
  end

  describe "encode/2" do
    test "encodes empty list" do
      binary = Group.encode([], &encode_entry/1)
      # Header: blockLength (u16), numInGroup (u16) - both 0
      assert binary == <<0::little-16, 0::little-16>>
    end

    test "rejects zero-width entries while preserving the empty representation" do
      encode_empty = fn _ -> <<>> end

      assert Group.encode([], encode_empty) == <<0, 0, 0, 0>>
      assert Group.encode_fast([], encode_empty, 0) == <<0, 0, 0, 0>>

      assert_raise ArgumentError, ~r/positive entry size/, fn ->
        Group.encode([:empty], encode_empty)
      end

      assert_raise ArgumentError, ~r/positive entry size/, fn ->
        Group.encode_fast([:empty], encode_empty, 0)
      end
    end

    test "encodes single entry" do
      entries = [%{price: 100, qty: 10}]
      binary = Group.encode(entries, &encode_entry/1)

      # Header: blockLength (u16), numInGroup (u16)
      assert <<12::little-16, 1::little-16, entry::binary>> = binary
      assert entry == <<100::little-64, 10::little-32>>
    end

    test "encodes multiple entries" do
      entries = [
        %{price: 100, qty: 10},
        %{price: 200, qty: 20},
        %{price: 300, qty: 30}
      ]

      binary = Group.encode(entries, &encode_entry/1)

      # Header: blockLength (u16), numInGroup (u16)
      assert <<12::little-16, 3::little-16, rest::binary>> = binary

      # Entries
      assert byte_size(rest) == 3 * 12
    end

    test "raises on inconsistent entry sizes" do
      entries = [%{price: 100, qty: 10}]

      assert_raise ArgumentError, ~r/same size/, fn ->
        Group.encode(entries, fn _ -> <<1, 2, 3>> end)
        |> then(fn _ ->
          # Force evaluation with second entry of different size
          Group.encode([%{price: 100, qty: 10}, %{price: 200, qty: 20}], fn
            %{price: 100} -> <<1, 2, 3>>
            _ -> <<1, 2, 3, 4, 5>>
          end)
        end)
      end
    end
  end

  describe "fixed group header bounds" do
    test "fast and generated encoders reject counts that exceed u16" do
      entries = List.duplicate(1, Group.max_entries())
      too_many = [1 | entries]
      encode_byte = fn byte -> <<byte>> end

      assert <<1::little-16, 65_535::little-16, body::binary>> =
               Group.encode_fast(entries, encode_byte, 1)

      assert byte_size(body) == length(entries)

      assert {:ok, <<1::little-16, 65_535::little-16, ^body::binary>>} =
               ByteGroup.encode(%ByteGroup{entries: entries}, header: false)

      assert_raise ArgumentError, ~r/Group entry count 65536 exceeds u16 max/, fn ->
        Group.encode_fast(too_many, encode_byte, 1)
      end

      assert {:error, %GridCodec.ValidationError{} = error} =
               ByteGroup.encode(%ByteGroup{entries: too_many}, header: false)

      assert Exception.message(error) =~ "Group entry count 65536 exceeds u16 max"
    end

    test "fast and generated encoders reject widths that exceed u16" do
      width = Group.max_entry_size()
      payload = :binary.copy(<<1>>, width)
      too_wide = <<payload::binary, 1>>

      assert <<65_535::little-16, 1::little-16, ^payload::binary>> =
               Group.encode_fast([payload], &Function.identity/1, width)

      assert_raise ArgumentError, ~r/Entry size 65536 exceeds u16 max/, fn ->
        Group.encode_fast([too_wide], &Function.identity/1, width + 1)
      end

      assert {:ok, <<0, 0, 0, 0>>} =
               WideInlineGroup.encode(%WideInlineGroup{entries: []}, header: false)

      assert {:error, %GridCodec.ValidationError{} = error} =
               WideInlineGroup.encode(%WideInlineGroup{entries: [%{bytes: too_wide}]},
                 header: false
               )

      assert Exception.message(error) =~ "Entry size 65536 exceeds u16 max"
    end
  end

  describe "parse/3" do
    test "parses empty group" do
      binary = <<0::little-32, 0::little-32>>
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      assert Group.count(group) == 0
    end

    test "parses group with entries" do
      entries = [%{price: 100, qty: 10}, %{price: 200, qty: 20}]
      binary = Group.encode(entries, &encode_entry/1)

      {:ok, group} = Group.parse(binary, &decode_entry/1)

      assert Group.count(group) == 2
      assert Group.block_length(group) == 12
    end

    test "returns error on insufficient header" do
      binary = <<0, 1, 2>>
      {:error, reason} = Group.parse(binary, &decode_entry/1)

      assert {:insufficient_header, 3, 4} = reason
    end

    test "returns error on insufficient data" do
      # Header: blockLength=12, numInGroup=10, but no data
      binary = <<12::little-16, 10::little-16>>
      {:error, reason} = Group.parse(binary, &decode_entry/1)

      assert {:insufficient_data, 0, 120} = reason
    end

    test "returns error when max_entries exceeded" do
      # u16 max is 65535, but we limit to 100
      data = :binary.copy(<<0>>, 12 * 1000)
      binary = <<12::little-16, 1000::little-16, data::binary>>
      {:error, reason} = Group.parse(binary, &decode_entry/1, max_entries: 100)

      assert {:max_entries_exceeded, 1000, 100} = reason
    end

    test "returns error for zero block_length with non-zero entries" do
      binary = <<0::little-16, 2::little-16>>
      assert {:error, {:invalid_block_length, 0, 2}} = Group.parse(binary, &decode_entry/1)
    end

    test "returns error when max_bytes exceeded" do
      entries = for i <- 1..1000, do: %{price: i, qty: i}
      binary = Group.encode(entries, &encode_entry/1)

      {:error, reason} = Group.parse(binary, &decode_entry/1, max_bytes: 100)

      assert {:max_bytes_exceeded, _, 100} = reason
    end
  end

  describe "parse_with_rest!/2 and /3" do
    test "parse_with_rest!/2 raises catchable ArgumentError on empty/short binary" do
      assert_raise ArgumentError, ~r/Group binary too short/, fn ->
        Group.parse_with_rest!("", &decode_entry/1)
      end

      assert_raise ArgumentError, ~r/Group binary too short/, fn ->
        Group.parse_with_rest!(<<0, 1, 2>>, &decode_entry/1)
      end
    end

    test "parse_with_rest!/3 raises catchable ArgumentError on empty/short binary" do
      # Regression: the batch variant previously had no short-binary guard, so an
      # empty tail (a historical payload missing an appended `since:` group)
      # raised an uncatchable FunctionClauseError instead of the catchable
      # ArgumentError consumers rescue to synthesize an empty group.
      batch_decoder = fn _binary, acc -> acc end

      assert_raise ArgumentError, ~r/Group binary too short/, fn ->
        Group.parse_with_rest!("", &decode_entry/1, batch_decoder)
      end

      assert_raise ArgumentError, ~r/Group binary too short/, fn ->
        Group.parse_with_rest!(<<0, 1, 2>>, &decode_entry/1, batch_decoder)
      end
    end

    test "parse_with_rest!/3 parses a well-formed group and returns the rest" do
      entries = [%{price: 100, qty: 10}, %{price: 200, qty: 20}]
      binary = Group.encode(entries, &encode_entry/1)
      batch_decoder = fn _binary, acc -> acc end

      {group, rest} = Group.parse_with_rest!(binary <> "tail", &decode_entry/1, batch_decoder)

      assert Group.count(group) == 2
      assert Group.block_length(group) == 12
      assert rest == "tail"
    end

    test "all raising parser variants reject nonempty zero-width groups" do
      batch_decoder = fn _binary, acc -> acc end
      entry_decoder = &decode_entry/1
      binary = <<0, 0, 2, 0, 7>>

      for arguments <- [
            [binary, entry_decoder],
            [binary, entry_decoder, batch_decoder],
            [binary, entry_decoder, batch_decoder, 12, <<0::96>>]
          ] do
        assert_raise ArgumentError, ~r/positive entry size/, fn ->
          apply(Group, :parse_with_rest!, arguments)
        end
      end

      {group, <<7>>} = Group.parse_with_rest!(<<0, 0, 0, 0, 7>>, entry_decoder)
      assert Group.count(group) == 0
    end
  end

  test "generated fixed-group encoder rejects nonempty zero-width entries" do
    # Capture the field-macro diagnostic from this deliberately fieldless codec.
    {[{entry_codec, _}, {group_codec, _}], _diagnostics} =
      Code.with_diagnostics(fn ->
        Code.compile_string("""
        defmodule GridCodec.GroupTest.ZeroWidthEntry do
          use GridCodec.Struct, doc_examples: false

          defcodec do
            virtual :metadata, default: nil
          end
        end

        defmodule GridCodec.GroupTest.ZeroWidthGroup do
          use GridCodec.Struct, doc_examples: false

          defcodec do
            group :entries, of: GridCodec.GroupTest.ZeroWidthEntry
          end
        end
        """)
      end)

    assert entry_codec.block_length() == 0

    assert {:ok, <<0, 0, 0, 0>>} =
             group_codec.encode(struct(group_codec, entries: []), header: false)

    assert {:error, %GridCodec.ValidationError{} = error} =
             group_codec.encode(struct(group_codec, entries: [struct(entry_codec)]),
               header: false
             )

    assert Exception.message(error) =~ "positive entry size"
  end

  describe "get_entry/2" do
    test "returns entry at index" do
      entries = [%{price: 100, qty: 10}, %{price: 200, qty: 20}]
      binary = Group.encode(entries, &encode_entry/1)
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      assert {:ok, %{price: 100, qty: 10}} = Group.get_entry(group, 0)
      assert {:ok, %{price: 200, qty: 20}} = Group.get_entry(group, 1)
    end

    test "returns error for out of bounds index" do
      entries = [%{price: 100, qty: 10}]
      binary = Group.encode(entries, &encode_entry/1)
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      assert {:error, {:index_out_of_bounds, 1, 1}} = Group.get_entry(group, 1)
      assert {:error, {:index_out_of_bounds, -1, 1}} = Group.get_entry(group, -1)
    end

    test "returns error when entry boundaries exceed binary size" do
      group = %Group{
        binary: <<12::little-16, 1::little-16>>,
        num_in_group: 1,
        block_length: 12,
        entries_offset: 4,
        entry_decoder: &decode_entry/1
      }

      assert {:error, {:entry_out_of_bounds, 0, 4, 12, 4}} = Group.get_entry(group, 0)
    end
  end

  describe "get_field/3" do
    test "returns field from entry at index" do
      entries = [%{price: 100, qty: 10}, %{price: 200, qty: 20}]
      binary = Group.encode(entries, &encode_entry/1)
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      assert {:ok, 100} = Group.get_field(group, 0, :price)
      assert {:ok, 20} = Group.get_field(group, 1, :qty)
    end

    test "returns error for unknown field" do
      entries = [%{price: 100, qty: 10}]
      binary = Group.encode(entries, &encode_entry/1)
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      assert {:error, {:unknown_field, :nonexistent}} = Group.get_field(group, 0, :nonexistent)
    end
  end

  describe "iteration" do
    test "stream/1 returns lazy enumerable" do
      entries = for i <- 1..100, do: %{price: i * 100, qty: i}
      binary = Group.encode(entries, &encode_entry/1)
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      # Take first 5
      first_five =
        group
        |> Group.stream()
        |> Enum.take(5)

      assert length(first_five) == 5
      assert Enum.at(first_five, 0) == %{price: 100, qty: 1}
      assert Enum.at(first_five, 4) == %{price: 500, qty: 5}
    end

    test "map/2 transforms entries" do
      entries = [%{price: 100, qty: 10}, %{price: 200, qty: 20}]
      binary = Group.encode(entries, &encode_entry/1)
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      prices = Group.map(group, fn e -> e.price end)
      assert prices == [100, 200]
    end

    test "reduce/3 accumulates" do
      entries = [%{price: 100, qty: 10}, %{price: 200, qty: 20}]
      binary = Group.encode(entries, &encode_entry/1)
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      total_qty = Group.reduce(group, 0, fn e, acc -> acc + e.qty end)
      assert total_qty == 30
    end

    test "to_list/1 decodes all entries" do
      entries = [%{price: 100, qty: 10}, %{price: 200, qty: 20}]
      binary = Group.encode(entries, &encode_entry/1)
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      list = Group.to_list(group)
      assert list == entries
    end
  end

  describe "utilities" do
    test "total_size/1 returns total group size" do
      entries = [%{price: 100, qty: 10}, %{price: 200, qty: 20}]
      binary = Group.encode(entries, &encode_entry/1)
      {:ok, group} = Group.parse(binary, &decode_entry/1)

      # Header (4) + 2 entries × 12 bytes
      assert Group.total_size(group) == 4 + 2 * 12
    end

    test "rest/1 returns remaining binary" do
      entries = [%{price: 100, qty: 10}]
      group_binary = Group.encode(entries, &encode_entry/1)
      extra_data = "extra"
      binary = <<group_binary::binary, extra_data::binary>>

      {:ok, group} = Group.parse(binary, &decode_entry/1)
      assert Group.rest(group) == "extra"
    end

    test "rest/1 raises when group bounds exceed binary size" do
      group = %Group{
        binary: <<0::little-16, 0::little-16>>,
        num_in_group: 5,
        block_length: 10,
        entries_offset: 4,
        entry_decoder: &decode_entry/1
      }

      assert_raise ArgumentError, ~r/Invalid group bounds/, fn ->
        Group.rest(group)
      end
    end

    test "header_size/0 returns 4" do
      assert Group.header_size() == 4
    end

    test "max_entries/0 returns u16 max" do
      assert Group.max_entries() == 65_535
    end

    test "max_entry_size/0 returns u16 max" do
      assert Group.max_entry_size() == 65_535
    end
  end

  # ============================================================================
  # Property-Based Tests
  # ============================================================================

  describe "property: group roundtrip" do
    property "encode/decode roundtrip preserves data" do
      entry_gen =
        StreamData.fixed_map(%{
          price: Generators.u64(),
          qty: Generators.u32()
        })

      check all(
              entries <- StreamData.list_of(entry_gen, min_length: 0, max_length: 100),
              max_runs: 50
            ) do
        binary = Group.encode(entries, &encode_entry/1)
        {:ok, group} = Group.parse(binary, &decode_entry/1)

        assert Group.count(group) == length(entries)
        assert Group.to_list(group) == entries
      end
    end

    property "random access matches iteration" do
      entry_gen =
        StreamData.fixed_map(%{
          price: Generators.u64(),
          qty: Generators.u32()
        })

      check all(
              entries <- StreamData.list_of(entry_gen, min_length: 1, max_length: 50),
              max_runs: 30
            ) do
        binary = Group.encode(entries, &encode_entry/1)
        {:ok, group} = Group.parse(binary, &decode_entry/1)

        # Random access should match iteration
        for {expected, idx} <- Enum.with_index(entries) do
          {:ok, actual} = Group.get_entry(group, idx)
          assert actual == expected
        end
      end
    end
  end
end
