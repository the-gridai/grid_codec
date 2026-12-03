defmodule GridCodec.Lynx.JsonEcho do
  @moduledoc false

  # Implements the slice of the generated codec interface that
  # `GridCodec.Json` calls, and echoes what it receives. Generated
  # `encode/2` and `decode/1` are proved in their own laws; this module lets
  # the JSON laws state exactly what the adapter passes to any codec.
  defstruct [:count, :enabled]

  def __fields__, do: [:count, :enabled]

  def encode(struct, opts), do: {:ok, {struct, opts}}

  def decode(binary) when is_binary(binary) do
    if binary == "", do: {:error, :empty}, else: {:ok, %__MODULE__{count: binary, enabled: true}}
  end
end
