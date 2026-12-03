# credo:disable-for-this-file Credo.Check.Readability.ModuleDoc

# Calls a copying getter on a char-array field. Char arrays never decode to
# nil, so an inline nil clause in the generated copy would warn here under
# `mix compile --warnings-as-errors` (GridCodec issue #36).
defmodule GridCodec.CopyGetterFixture do
  require GridCodec.ZSEdge.CharCodec, as: CharCodec

  def ticker(wire), do: CharCodec.get(wire, :ticker, copy: true)
end
