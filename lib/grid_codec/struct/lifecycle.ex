defmodule GridCodec.Struct.Lifecycle do
  @moduledoc false

  @spec normalize_before_encode(module(), term()) :: {:ok, struct()} | {:error, term()}
  def normalize_before_encode(module, result) when is_atom(module) do
    normalize_hook_result(module, :invalid_before_encode_return, result)
  end

  @spec normalize_after_decode(module(), term()) :: {:ok, struct()} | {:error, term()}
  def normalize_after_decode(module, result) when is_atom(module) do
    normalize_hook_result(module, :invalid_after_decode_return, result)
  end

  defp normalize_hook_result(module, _hook, %{__struct__: struct_module} = struct)
       when struct_module == module do
    {:ok, struct}
  end

  defp normalize_hook_result(module, _hook, {:ok, %{__struct__: struct_module} = struct})
       when struct_module == module do
    {:ok, struct}
  end

  defp normalize_hook_result(_module, _hook, {:error, _reason} = error), do: error

  defp normalize_hook_result(_module, invalid_return, other) do
    {:error, {invalid_return, other}}
  end
end
