# credo:disable-for-this-file Credo.Check.Readability.ModuleDoc

# The dispatch module sorts before its codec, so the parallel compiler reaches
# it first. Dispatch must compile its codecs before inspecting their exports.
defmodule GridCodec.LoadOrder.Dispatch do
  use GridCodec.Dispatch

  codecs([GridCodec.LoadOrder.Source])
end
