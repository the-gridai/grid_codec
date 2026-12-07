defmodule GridCodec.Lynx.LifecycleOutcomeTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Struct.Lifecycle

  defp specified(codec, result, tag) do
    case result do
      {:error, _} -> result
      {:ok, %{__struct__: ^codec}} -> result
      %{__struct__: ^codec} -> {:ok, result}
      _ -> {:error, {tag, result}}
    end
  end

  laws "lifecycle hook outcome normalization" do
    postlude("lifecycle_outcome_lean")

    law lifecycle_normalizes_every_hook_result(codec, result),
      requires: is_atom(codec),
      ensures:
        Lifecycle.normalize_before_encode(codec, result) ===
          specified(codec, result, :invalid_before_encode_return) and
          Lifecycle.normalize_after_decode(codec, result) ===
            specified(codec, result, :invalid_after_decode_return),
      proof: ~LEAN"exact GridCodecProofs.LifecycleOutcome.normalize codec result requires"
  end
end
