# credo:disable-for-this-file Credo.Check.Readability.ModuleDoc

defmodule GridCodec.LoadOrder.Source do
  use GridCodec.Struct, template_id: 8990, schema_id: 89, doc_examples: false

  defcodec do
    field(:lower, :u8)
    field(:upper, :u8)
  end

  validations do
    validate(compare(:lower, :<=, :upper), name: :ordered)
  end
end

defmodule GridCodec.LoadOrder.Target do
  def encode(fields), do: {:ok, {:raw, fields}}
  def new_binary(fields), do: {:ok, {:validated, fields}}
end
