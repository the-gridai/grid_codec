defmodule GridCodec.Lynx.OrderedOctets do
  use GridCodec.Struct, template_id: 506, schema_id: 113, validate: true, doc_examples: false

  defcodec do
    field(:lower, :u8)
    field(:upper, :u8)
  end

  validations do
    validate(compare(:lower, :<=, :upper), name: :ordered)
  end
end
