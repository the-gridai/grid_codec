defmodule GridCodec.Lynx.ScalarLabels do
  use GridCodec.Struct, template_id: 507, doc_examples: false

  defcodec do
    group(:labels, of: :string16)
  end
end
