defmodule GridCodec.Lynx.CopyRecord do
  use GridCodec.Struct, template_id: 508, doc_examples: false

  defcodec do
    field(:trace, :uuid)
    field(:symbol, GridCodec.Lynx.Types.Symbol)
    field(:count, :u32)
  end
end
