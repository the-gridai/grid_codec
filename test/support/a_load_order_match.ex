# credo:disable-for-this-file Credo.Check.Readability.ModuleDoc

# The match module sorts before its codec, so the parallel compiler reaches it
# first. defmatch must compile the codec before inspecting its exports.
defmodule GridCodec.LoadOrder.Matches do
  import GridCodec.Match

  defmatch(:lower_one?, GridCodec.LoadOrder.Source, do: where(lower == 1))
end
