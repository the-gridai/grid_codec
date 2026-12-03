defmodule GridCodec.Lynx.OctetRecord do
  use GridCodec.Struct, template_id: 0x1235, doc_examples: false

  defcodec do
    field(:count, :u8)
    field(:enabled, :bool)
  end
end
