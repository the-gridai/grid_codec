defmodule GridCodec.MalformedDecodeTest do
  use ExUnit.Case, async: true

  defmodule Bill do
    use GridCodec.Struct, doc_examples: false

    defcodec do
      field :id, :u8
      field :memo, :string16
    end
  end

  defmodule Book do
    use GridCodec.Struct, template_id: 77, doc_examples: false

    defcodec do
      field :id, :u8

      group :items do
        field :x, :u16
      end

      group :labels, of: :string16
      group :scores, of: :u32
      group :bills, of: GridCodec.MalformedDecodeTest.Bill, framing: :length_prefixed
    end
  end

  defp book do
    %Book{
      id: 1,
      items: [%{x: 1}, %{x: 2}],
      labels: ["ab", "cde"],
      scores: [7, 8],
      bills: [%Bill{id: 2, memo: "x"}]
    }
  end

  defp decode_safely(fun) do
    fun.()
  rescue
    exception -> {:raised, exception}
  end

  test "every truncation of a message returns an error instead of raising" do
    {:ok, framed} = Book.encode(book())
    {:ok, payload} = Book.encode(book(), header: false)

    for {wire, opts} <- [{framed, []}, {payload, [header: false]}],
        size <- 0..(byte_size(wire) - 1) do
      result = decode_safely(fn -> Book.decode(binary_part(wire, 0, size), opts) end)

      assert match?({:error, _}, result),
             "#{inspect(opts)} prefix of #{size} bytes returned #{inspect(result)}"
    end
  end

  defmodule Named do
    use GridCodec.Struct, template_id: 78, doc_examples: false

    defcodec do
      field :id, :u8
      field :name, :string16
    end
  end

  test "a partial variable-length field is an error, not an absent field" do
    {:ok, payload} = Named.encode(%Named{id: 1, name: "hello"}, header: false)

    # The empty tail is the historical-writer case and still reads as absent.
    assert {:ok, %Named{id: 1, name: nil}} = Named.decode(<<1>>, header: false)

    for size <- 2..(byte_size(payload) - 1) do
      assert Named.decode(binary_part(payload, 0, size), header: false) ==
               {:error, :invalid_binary},
             "prefix of #{size} bytes"
    end
  end

  test "a scalar frame must contain exactly its value" do
    {:ok, payload} = Book.encode(%{book() | labels: ["ab"]}, header: false)
    {:ok, decoded} = Book.decode(payload, header: false)
    assert decoded.labels == ["ab"]

    frame = <<1::little-32, 4::little-16, 2::little-16, "ab">>
    [prefix, suffix] = :binary.split(payload, frame)

    longer_frame = <<1::little-32, 6::little-16, 2::little-16, "ab", 0xEE, 0xEE>>
    shorter_frame = <<1::little-32, 4::little-16, 3::little-16, "ab">>

    assert Book.decode(prefix <> longer_frame <> suffix, header: false) ==
             {:error, :invalid_binary}

    assert Book.decode(prefix <> shorter_frame <> suffix, header: false) ==
             {:error, :invalid_binary}
  end

  test "the framed group parser carries an entry decoder error" do
    decoder = fn _payload -> {:error, :bad_entry} end

    error =
      assert_raise MatchError, fn ->
        GridCodec.Group.parse_framed_with_rest!(<<1::little-32, 1::little-16, 0>>, decoder)
      end

    assert error.term == {:error, :bad_entry}
  end
end
