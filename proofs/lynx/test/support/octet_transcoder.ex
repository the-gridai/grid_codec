defmodule GridCodec.Lynx.TranscodeTarget do
  @moduledoc false

  # Tags the field map with the entry point the transcoder chose.
  def encode(fields), do: {:ok, {:raw, fields}}
  def new_binary(fields), do: {:ok, {:validated, fields}}
  def boxed(value), do: {:boxed, value}
end

defmodule GridCodec.Lynx.OctetTranscoder do
  @moduledoc false
  use GridCodec.Transcoder,
    source: GridCodec.Lynx.OrderedOctets,
    target: GridCodec.Lynx.TranscodeTarget,
    validate: :source

  field(:lower, to: :low)
  field(:upper, transform: &GridCodec.Lynx.TranscodeTarget.boxed/1)
end
