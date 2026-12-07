defmodule GridCodec.Lynx.RefinementTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Lynx.{CheckedRefinedOctet, LowOctet, UncheckedRefinedOctet}
  alias GridCodec.Types.U8
  require CheckedRefinedOctet

  defmodule Base do
    @behaviour GridCodec.Type

    defdelegate size(), to: U8
    defdelegate alignment(), to: U8
    defdelegate null_value(), to: U8
    defdelegate encode_ast(field, default, endian, data), to: U8
    defdelegate decode_pattern_ast(value, endian), to: U8
    defdelegate getter_ast(offset, endian, payload), to: U8
    defdelegate get_value(binary, offset, endian), to: U8

    # The argument supplies the base's result, so every result can be tested.
    def coerce_ast(input) do
      quote do
        {:base_result, result} = unquote(input)
        result
      end
    end

    def validate_ast(value, _field, _codec) do
      quote do
        case unquote(value) do
          {:base_failure, reason} -> :erlang.error(reason)
          _ -> :ok
        end
      end
    end
  end

  defmodule Refined do
    use Lynx.Recorder
    use GridCodec.Type.Refined, base: Base

    @impl true
    def refine({:accept, _value}), do: :ok
    def refine({:reject, reason}), do: {:error, reason}
    def refine(value), do: :erlang.error({:unexpected_refinement, value})
  end

  input = Macro.var(:input, nil)
  defp coerce(unquote(input)), do: unquote(Refined.coerce_ast(input))

  defp validate(unquote(input)) do
    try do
      unquote(Refined.validate_ast(input, :value, :fixture))
    catch
      :error, reason -> {:error, reason}
    end
  end

  defp expected_rejection(reason) do
    {:error,
     %GridCodec.ValidationError{
       code: :invariant_failed,
       details: %{
         module: :fixture,
         name: :value,
         description: reason,
         metadata: %{type: Refined, validation: :type_refinement}
       }
     }}
  end

  laws "refinement boundary expansion", options: [maxRecDepth: 8192] do
    law refined_coercion_preserves_base_results_and_checks_the_coerced_value(value, reason),
      ensures:
        {coerce({:base_result, {:ok, nil}}), coerce({:base_result, {:error, reason}}),
         coerce({:base_result, {:ok, {:accept, value}}}),
         coerce({:base_result, {:ok, {:reject, reason}}})} ===
          {{:ok, nil}, {:error, reason}, {:ok, {:accept, value}}, {:error, reason}},
      proof: ~LEAN"""
      simp [«refined_coercion_preserves_base_results_and_checks_the_coerced_value:ensures/2»,
        «coerce/1», Elixir.GridCodec.Lynx.RefinementTest.Refined.«refine/1»]
      """

    law refined_validation_respects_base_failure_nil_and_refinement_result(value, reason),
      ensures:
        {validate({:base_failure, reason}), validate(nil), validate({:accept, value}),
         validate({:reject, reason})} ===
          {{:error, reason}, :ok, :ok, expected_rejection(reason)},
      proof: ~LEAN"""
      simp [«refined_validation_respects_base_failure_nil_and_refinement_result:ensures/2»,
        «validate/1», «expected_rejection/1», Elixir.GridCodec.Lynx.RefinementTest.Refined.«refine/1»,
        Elixir.GridCodec.ValidationError.«invariant_failed/4»,
        Lynx.Except.tryWith, Lynx.Exception.classTerm, Lynx.Exception.reason]
      """
  end

  defp checked_reference(value) do
    if value < 128 do
      {:ok, <<value>>}
    else
      public_rejection()
    end
  end

  defp public_rejection do
    {:error,
     %GridCodec.ValidationError{
       code: :invariant_failed,
       details: %{
         module: CheckedRefinedOctet,
         name: :value,
         description: "must be below 128",
         metadata: %{type: LowOctet, validation: :type_refinement}
       }
     }}
  end

  defp decoded_value(255), do: nil
  defp decoded_value(value), do: value

  defp decoded_checked_reference(value) do
    if value == 255 or value < 128 do
      {:ok, %CheckedRefinedOctet{value: decoded_value(value)}}
    else
      public_rejection()
    end
  end

  laws "public refinement boundaries", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("refinement_lean")

    cutoff &String.Chars.to_string/1
    cutoff &Kernel.inspect/1
    cutoff &Kernel.inspect/2
    cutoff &ArgumentError.exception/1
    cutoff &Kernel.Utils.raise/1
    cutoff &Exception.message/1
    cutoff &Exception.normalize/3
    cutoff &Enum.uniq_by/2
    cutoff &GridCodec.ValidationError.field_from_argument_error/1

    law validated_and_unchecked_refined_octet_writers_respect_the_boundary(value),
      requires: is_integer(value) and value >= 0 and value <= 255,
      ensures:
        CheckedRefinedOctet.encode(%CheckedRefinedOctet{value: value}, header: false) ===
          checked_reference(value) and
          UncheckedRefinedOctet.encode(%UncheckedRefinedOctet{value: value}, header: false) ===
            {:ok, <<value>>},
      proof: ~LEAN"exact GridCodecProofs.Refinement.public_writers value requires"

    law refined_octet_writers_preserve_the_base_nil_sentinel,
      ensures:
        {CheckedRefinedOctet.encode(%CheckedRefinedOctet{}, header: false),
         UncheckedRefinedOctet.encode(%UncheckedRefinedOctet{}, header: false)} ===
          {{:ok, <<255>>}, {:ok, <<255>>}},
      proof: ~LEAN"cbv"

    law refined_octet_reads_base_wire_and_checks_explicit_decoded_validation(value, suffix),
      requires: is_integer(value) and value >= 0 and value <= 255 and is_binary(suffix),
      ensures:
        (
          wire = <<value, suffix::binary>>

          CheckedRefinedOctet.get(wire, :value, header: false) === decoded_value(value) and
            CheckedRefinedOctet.decode(wire, header: false) ===
              {:ok, %CheckedRefinedOctet{value: decoded_value(value)}} and
            CheckedRefinedOctet.decode(wire, header: false, validate: :decoded) ===
              decoded_checked_reference(value)
        ),
      proof: ~LEAN"exact GridCodecProofs.Refinement.public_readers value suffix requires"
  end
end
