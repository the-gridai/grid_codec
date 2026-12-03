defmodule GridCodec.Lynx.Record do
  use GridCodec.Struct, template_id: 0x1234, version: 2, doc_examples: false

  defcodec do
    field(:count, :u16)
    field(:balance, :i16)
    field(:enabled, :bool)
  end
end
