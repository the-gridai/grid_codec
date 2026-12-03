defmodule GridCodec.Lynx.HookedOctet do
  use GridCodec.Struct,
    template_id: 413,
    schema_id: 803,
    version: 7,
    validate: true,
    doc_examples: false

  defcodec do
    field(:value, :u8, presence: :required)
    virtual(:decision)
    virtual(:observed_header)
  end

  @impl GridCodec.Struct
  def before_encode(%__MODULE__{decision: {:write, value}} = struct, nil),
    do: {:ok, %{struct | value: value}}

  def before_encode(
        %__MODULE__{decision: {:write, value}} = struct,
        %{block_length: 1, template_id: 413, schema_id: 803, version: 7}
      ),
      do: %{struct | value: value + 1}

  def before_encode(%__MODULE__{decision: {:invalid, reason}}, header),
    do: {:invalid, reason, header}

  def before_encode(%__MODULE__{decision: {:stop, reason}}, header),
    do: {:error, {reason, header}}

  def before_encode(%__MODULE__{}, header), do: {:error, {:unexpected_header, header}}

  @impl GridCodec.Struct
  def after_decode(%__MODULE__{value: 42}, header), do: {:error, {:refused, header}}
  def after_decode(%__MODULE__{value: 43}, header), do: {:invalid, header}

  # This would repair the null sentinel if wire failures reached the hook.
  def after_decode(%__MODULE__{value: nil} = struct, header),
    do: %{struct | value: 0, observed_header: header}

  def after_decode(%__MODULE__{} = struct, header),
    do: {:ok, %{struct | observed_header: header}}
end
