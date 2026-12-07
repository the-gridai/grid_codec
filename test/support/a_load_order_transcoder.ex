# credo:disable-for-this-file Credo.Check.Readability.ModuleDoc

# The transcoder sorts before its source and target, so the parallel compiler
# reaches it first. The transcoder must compile them before inspecting their
# exports (GridCodec issue #37).
defmodule GridCodec.LoadOrder.Transcoder do
  use GridCodec.Transcoder,
    source: GridCodec.LoadOrder.Source,
    target: GridCodec.LoadOrder.Target,
    validate: :both

  field(:lower)
  field(:upper)
end
