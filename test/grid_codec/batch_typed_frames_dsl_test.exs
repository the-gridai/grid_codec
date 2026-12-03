defmodule GridCodec.BatchTypedFramesDslTest do
  use ExUnit.Case, async: true

  alias GridCodec.TestSupport.Batch.LargeCommand
  alias GridCodec.TestSupport.Batch.MediumCommand
  alias GridCodec.TestSupport.Batch.SmallCommand
  alias GridCodec.TestSupport.Batch.VariableCommand

  defmodule VariableCommandsTF do
    use GridCodec.Struct, template_id: 762, schema_id: 70, version: 1

    defcodec do
      field :batch_id, :u64

      batch(:commands,
        any_of: [GridCodec.TestSupport.Batch.VariableCommand],
        strategy: :typed_frames
      )
    end
  end

  defmodule MarketCommandsTF do
    use GridCodec.Struct, template_id: 760, schema_id: 70, version: 1

    defcodec do
      field :market_id, :uuid

      batch(:commands,
        any_of: [
          GridCodec.TestSupport.Batch.SmallCommand,
          GridCodec.TestSupport.Batch.MediumCommand,
          GridCodec.TestSupport.Batch.LargeCommand
        ],
        strategy: :typed_frames
      )
    end
  end

  defmodule MarketCommandsPU do
    use GridCodec.Struct, template_id: 761, schema_id: 70, version: 1

    defcodec do
      field :market_id, :uuid

      batch(:commands,
        any_of: [
          GridCodec.TestSupport.Batch.SmallCommand,
          GridCodec.TestSupport.Batch.MediumCommand,
          GridCodec.TestSupport.Batch.LargeCommand
        ],
        strategy: :padded_union
      )
    end
  end

  defmodule TextEntry do
    use GridCodec.Struct, template_id: 762, schema_id: 70, version: 1

    defcodec do
      field :text, :string32
    end
  end

  defmodule TextBatch do
    use GridCodec.Struct, template_id: 763, schema_id: 70, version: 1

    defcodec do
      field :id, :u8
      batch(:entries, any_of: [TextEntry], strategy: :typed_frames)
    end
  end

  defp make_small(id), do: %SmallCommand{order_id: id, timestamp: 1_000_000}

  defp make_medium(id),
    do: %MediumCommand{
      order_id: id,
      user_id: 42,
      symbol: <<1::128>>,
      price: 10_000,
      quantity: 100,
      flags: 0
    }

  defp make_large(id),
    do: %LargeCommand{
      order_id: id,
      user_id: 42,
      symbol: <<2::128>>,
      price: 10_000,
      quantity: 500,
      limit_price: 10_050,
      stop_price: 9_950,
      flags: 1,
      side: 0,
      order_type: 1,
      time_in_force: 2,
      reserved: 0,
      timestamp: 1_000_000
    }

  defp strip(entry) when is_struct(entry), do: Map.from_struct(entry)
  defp strip(entry) when is_map(entry), do: entry

  describe "typed_frames DSL payload lengths" do
    test "roundtrips a maximum-length payload between other frames" do
      entries = [
        %VariableCommand{command_id: 1, body: "before"},
        %VariableCommand{command_id: 2, body: :binary.copy("x", 65_535 - 12)},
        %VariableCommand{command_id: 3, body: "after"}
      ]

      assert {:ok, payload} = VariableCommand.encode(Enum.at(entries, 1), header: false)
      assert byte_size(payload) == 65_535
      original = %VariableCommandsTF{batch_id: 1, commands: entries}

      for opts <- [[], [header: false]] do
        assert {:ok, binary} = VariableCommandsTF.encode(original, opts)
        assert {:ok, decoded} = VariableCommandsTF.decode(binary, opts)

        assert Enum.map(GridCodec.Batch.to_list(decoded.commands), fn {_seq, _tag, entry} ->
                 entry
               end) == entries
      end
    end

    for payload_size <- [65_536, 65_537, 131_072] do
      test "rejects a #{payload_size}-byte payload with validation enabled or disabled" do
        entry = %VariableCommand{
          command_id: 1,
          body: :binary.copy("x", unquote(payload_size) - 12)
        }

        assert {:ok, payload} = VariableCommand.encode(entry, header: false)
        assert byte_size(payload) == unquote(payload_size)
        original = %VariableCommandsTF{batch_id: 1, commands: [entry]}

        for opts <- [[], [header: false], [validate: true], [validate: false]] do
          assert {:error, %GridCodec.ValidationError{} = error} =
                   VariableCommandsTF.encode(original, opts)

          assert Exception.message(error) =~
                   "TypedFrames payload length #{unquote(payload_size)} exceeds u16 max (65535)"
        end
      end
    end
  end

  describe "typed_frames DSL integration" do
    test "both typed-frame writers enforce the sixteen-bit payload length" do
      specs = [{0, TextEntry, TextEntry.block_length()}]
      max_entry = %TextEntry{text: :binary.copy(<<1>>, 65_531)}
      oversized_entry = %TextEntry{text: :binary.copy(<<1>>, 65_532)}

      assert {:ok, wire} = GridCodec.Batch.TypedFrames.encode([max_entry], specs)
      assert <<_header::binary-size(8), 0::little-32, 0, 65_535::little-16, _::binary>> = wire
      assert {:ok, encoded} = TextBatch.encode(%TextBatch{id: 1, entries: [max_entry]})
      assert {:ok, decoded} = TextBatch.decode(encoded)
      assert {:ok, {0, 0, %{text: text}}} = GridCodec.Batch.get(decoded.entries, 0)
      assert text == max_entry.text

      message = "TypedFrames payload length 65536 exceeds u16 max (65535)"

      assert_raise ArgumentError, message, fn ->
        GridCodec.Batch.TypedFrames.encode([oversized_entry], specs)
      end

      assert {:error, %GridCodec.ValidationError{} = error} =
               TextBatch.encode(%TextBatch{id: 1, entries: [oversized_entry]})

      assert Exception.message(error) =~ message
    end

    test "struct is created with commands field" do
      cmd = %MarketCommandsTF{}
      assert cmd.commands == []
      assert cmd.market_id == nil
    end

    test "encode and decode roundtrip" do
      entries = [make_large(1), make_medium(2), make_small(3)]

      original = %MarketCommandsTF{
        market_id: <<42::128>>,
        commands: entries
      }

      {:ok, binary} = MarketCommandsTF.encode(original)
      {:ok, decoded} = MarketCommandsTF.decode(binary)

      assert decoded.market_id == <<42::128>>
      assert %GridCodec.Batch{strategy: :typed_frames} = decoded.commands
      assert GridCodec.Batch.count(decoded.commands) == 3
    end

    test "batch entries decode with correct types and order" do
      entries = [make_large(1), make_medium(2), make_small(3), make_large(4)]

      original = %MarketCommandsTF{
        market_id: <<0::128>>,
        commands: entries
      }

      {:ok, binary} = MarketCommandsTF.encode(original)
      {:ok, decoded} = MarketCommandsTF.decode(binary)

      result = GridCodec.Batch.to_list(decoded.commands)
      assert length(result) == 4

      [{0, 2, d0}, {1, 1, d1}, {2, 0, d2}, {3, 2, d3}] = result

      assert strip(d0) == strip(make_large(1))
      assert strip(d1) == strip(make_medium(2))
      assert strip(d2) == strip(make_small(3))
      assert strip(d3) == strip(make_large(4))
    end

    test "O(1) random access via get/2" do
      entries = [make_small(10), make_medium(20), make_large(30)]

      original = %MarketCommandsTF{market_id: <<0::128>>, commands: entries}
      {:ok, binary} = MarketCommandsTF.encode(original)
      {:ok, decoded} = MarketCommandsTF.decode(binary)

      {:ok, {0, 0, d0}} = GridCodec.Batch.get(decoded.commands, 0)
      {:ok, {1, 1, d1}} = GridCodec.Batch.get(decoded.commands, 1)
      {:ok, {2, 2, d2}} = GridCodec.Batch.get(decoded.commands, 2)

      assert strip(d0) == strip(make_small(10))
      assert strip(d1) == strip(make_medium(20))
      assert strip(d2) == strip(make_large(30))
    end

    test "by_type filters entries" do
      entries = [make_large(1), make_small(2), make_large(3), make_medium(4), make_small(5)]

      original = %MarketCommandsTF{market_id: <<0::128>>, commands: entries}
      {:ok, binary} = MarketCommandsTF.encode(original)
      {:ok, decoded} = MarketCommandsTF.decode(binary)

      smalls = GridCodec.Batch.by_type(decoded.commands, SmallCommand)
      assert length(smalls) == 2

      larges = GridCodec.Batch.by_type(decoded.commands, LargeCommand)
      assert length(larges) == 2

      mediums = GridCodec.Batch.by_type(decoded.commands, MediumCommand)
      assert length(mediums) == 1
    end

    test "stream is lazy" do
      entries =
        Enum.map(0..99, fn i ->
          case rem(i, 3) do
            0 -> make_large(i)
            1 -> make_medium(i)
            2 -> make_small(i)
          end
        end)

      original = %MarketCommandsTF{market_id: <<0::128>>, commands: entries}
      {:ok, binary} = MarketCommandsTF.encode(original)
      {:ok, decoded} = MarketCommandsTF.decode(binary)

      first_5 = decoded.commands |> GridCodec.Batch.stream() |> Enum.take(5)
      assert length(first_5) == 5

      seqs = Enum.map(first_5, fn {seq, _, _} -> seq end)
      assert seqs == [0, 1, 2, 3, 4]
    end

    test "empty batch roundtrip" do
      original = %MarketCommandsTF{market_id: <<0::128>>, commands: []}
      {:ok, binary} = MarketCommandsTF.encode(original)
      {:ok, decoded} = MarketCommandsTF.decode(binary)

      assert %GridCodec.Batch{strategy: :typed_frames} = decoded.commands
      assert GridCodec.Batch.count(decoded.commands) == 0
      assert GridCodec.Batch.to_list(decoded.commands) == []
    end

    test "header: false roundtrip" do
      entries = [make_large(1), make_small(2)]
      original = %MarketCommandsTF{market_id: <<0::128>>, commands: entries}

      {:ok, with_header} = MarketCommandsTF.encode(original)
      {:ok, without_header} = MarketCommandsTF.encode(original, header: false)

      assert byte_size(without_header) == byte_size(with_header) - 8

      {:ok, decoded} = MarketCommandsTF.decode(without_header, header: false)
      assert GridCodec.Batch.count(decoded.commands) == 2
    end

    test "wire size is smaller than padded_union for varied types" do
      entries = [make_small(1), make_large(2), make_small(3), make_large(4)]

      tf_original = %MarketCommandsTF{market_id: <<0::128>>, commands: entries}
      {:ok, tf_binary} = MarketCommandsTF.encode(tf_original)

      pu_original = %MarketCommandsPU{market_id: <<0::128>>, commands: entries}
      {:ok, pu_binary} = MarketCommandsPU.encode(pu_original)

      assert byte_size(tf_binary) < byte_size(pu_binary)
    end

    test "strategy/1 returns :typed_frames" do
      original = %MarketCommandsTF{market_id: <<0::128>>, commands: [make_small(1)]}
      {:ok, binary} = MarketCommandsTF.encode(original)
      {:ok, decoded} = MarketCommandsTF.decode(binary)

      assert GridCodec.Batch.strategy(decoded.commands) == :typed_frames
    end
  end
end
