defmodule GridCodec.Lynx.LowOctet do
  use GridCodec.Type.Refined, base: :u8

  @impl true
  def refine(value) when is_integer(value) and value < 128, do: :ok
  def refine(_value), do: {:error, "must be below 128"}
end

defmodule GridCodec.Lynx.CheckedRefinedOctet do
  use GridCodec.Struct, validate: true, doc_examples: false

  defcodec do
    field(:value, GridCodec.Lynx.LowOctet)
  end
end

defmodule GridCodec.Lynx.UncheckedRefinedOctet do
  use GridCodec.Struct, doc_examples: false

  defcodec do
    field(:value, GridCodec.Lynx.LowOctet)
  end
end

defmodule GridCodec.Lynx.ConstructedRefinedOctet do
  use GridCodec.Struct, validate: true, doc_examples: false

  defcodec do
    field(:value, GridCodec.Lynx.LowOctet)
    virtual(:cache, default: :cold, validate: false)
  end
end
