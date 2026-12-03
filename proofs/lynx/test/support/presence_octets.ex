defmodule GridCodec.Lynx.PresenceOctets do
  use GridCodec.Struct, template_id: 0x1240, doc_examples: false

  defcodec do
    field(:id, :u8, presence: :required)
    field(:level, :u8, presence: :constant, value: 3)
    field(:count, :u8, default: 5)
    field(:plain, :u8)
    virtual(:cache, default: %{})
  end
end
