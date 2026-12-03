defmodule GridCodec.Lynx.MixedRecord do
  use GridCodec.Struct, template_id: 0x1236, doc_examples: false

  defcodec do
    field(:count, :u8)
    field(:label, :string8)
  end
end
