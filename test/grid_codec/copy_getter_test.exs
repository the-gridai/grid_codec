defmodule GridCodec.CopyGetterTest do
  use ExUnit.Case, async: true

  alias GridCodec.ZSEdge.CharCodec

  test "copying char-array getter returns an independent copy" do
    {:ok, wire} = CharCodec.encode(%CharCodec{ticker: "AAPL"})

    ticker = GridCodec.CopyGetterFixture.ticker(wire)

    assert ticker == "AAPL"
    assert :binary.referenced_byte_size(ticker) == byte_size(ticker)
  end
end
