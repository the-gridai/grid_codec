defmodule GridCodec.Lynx.EnumDispatchTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Types.Enum, as: WireEnum

  defp declarations?([]), do: true

  defp declarations?([{label, code} | rest]) when is_atom(label) and is_integer(code),
    do: declarations?(rest)

  defp declarations?(_), do: false

  defp run_literal_clauses([], _value), do: :missing
  defp run_literal_clauses([{:->, [], [[value], result]} | _rest], value), do: {:found, result}
  defp run_literal_clauses([_clause | rest], value), do: run_literal_clauses(rest, value)

  defp declared_code([], _label), do: :missing
  defp declared_code([{label, code} | _rest], label), do: {:found, code}
  defp declared_code([_declaration | rest], label), do: declared_code(rest, label)

  defp declared_label([], _code), do: :missing
  defp declared_label([{label, code} | _rest], code), do: {:found, label}
  defp declared_label([_declaration | rest], code), do: declared_label(rest, code)

  defp generated_dispatch(declarations, label, code) do
    {run_literal_clauses(WireEnum.declaration_clauses(declarations, :encode), label),
     run_literal_clauses(WireEnum.declaration_clauses(declarations, :decode), code)}
  end

  defp generated_cases(declarations, input, null, variable) do
    writer =
      WireEnum.encode_case_ast(
        input,
        null,
        WireEnum.declaration_clauses(declarations, :encode),
        variable
      )

    reader =
      WireEnum.decode_case_ast(
        input,
        null,
        WireEnum.declaration_clauses(declarations, :decode),
        variable
      )

    {writer, reader}
  end

  defp declared_cases([], variable) do
    writer_pattern = {:when, [], [variable, {:is_integer, [], [variable]}]}
    {[{:->, [], [[writer_pattern], variable]}], [{:->, [], [[variable], variable]}]}
  end

  defp declared_cases([{label, code} | rest], variable) do
    {writers, readers} = declared_cases(rest, variable)
    {[{:->, [], [[label], code]} | writers], [{:->, [], [[code], label]} | readers]}
  end

  defp case_reference(declarations, input, null, variable) do
    {writers, readers} = declared_cases(declarations, variable)

    {{:case, [], [input, [{:do, [{:->, [], [[nil], null]} | writers]}]]},
     {:case, [], [input, [{:do, [{:->, [], [[null], nil]} | readers]}]]}}
  end

  laws "generated literal enum dispatch", options: [maxRecDepth: 8192] do
    postlude("enum_dispatch_lean")

    termination_suffix &WireEnum.declaration_clauses/2, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.declarations?/1, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.run_literal_clauses/2, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.declared_code/2, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.declared_label/2, ~LEAN"partial_fixpoint"
    termination_suffix &__MODULE__.declared_cases/2, ~LEAN"partial_fixpoint"

    law enum_generated_clauses_follow_declaration_order(declarations, label, code),
      requires: declarations?(declarations) and is_atom(label) and is_integer(code),
      expects:
        generated_dispatch(declarations, label, code) ===
          {declared_code(declarations, label), declared_label(declarations, code)},
      proof: ~LEAN"exact GridCodecProofs.EnumDispatch.dispatch declarations label code requires"

    law enum_cases_place_sentinels_before_declarations_and_fallbacks_last(
          declarations,
          input,
          null,
          fallback_var
        ),
        requires: declarations?(declarations),
        expects:
          generated_cases(declarations, input, null, fallback_var) ===
            case_reference(declarations, input, null, fallback_var),
        proof:
          ~LEAN"exact GridCodecProofs.EnumDispatch.wireCases declarations input null fallback_var requires"
  end
end
