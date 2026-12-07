defmodule GridCodec.Lynx.BreakingPolicyTest do
  use ExUnit.Case
  use Lynx.Case

  alias GridCodec.Breaking.Issue
  alias GridCodec.Breaking.Policy

  # The documented defaults: wire and source rules fail, apart from two
  # advisory wire rules. Documentation drift reports additions as info and
  # other changes as warnings.
  def default(:WIRE_VAR_FIELD_ADDED, :wire), do: :info
  def default(:WIRE_FIXED_APPEND_BEFORE_TAIL, :wire), do: :warning
  def default(:DOC_FIELD_DOC_ADDED, :docs), do: :info
  def default(:DOC_GROUP_DOC_ADDED, :docs), do: :info
  def default(:DOC_GROUP_FIELD_DOC_ADDED, :docs), do: :info
  def default(:DOC_ENUM_VALUE_DOC_ADDED, :docs), do: :info
  def default(_rule, :docs), do: :warning
  def default(_rule, _category), do: :error

  def expected(rule, category, overrides) do
    case Map.get(overrides, rule) do
      nil -> default(rule, category)
      false -> default(rule, category)
      severity -> severity
    end
  end

  def issues?([]), do: true

  def issues?([%Issue{} = issue | rest])
      when is_map_key(issue, :rule) and is_map_key(issue, :category) and
             is_map_key(issue, :severity),
      do: issues?(rest)

  def issues?(_), do: false

  def attached([], _overrides), do: []

  def attached([%Issue{} = issue | rest], overrides) do
    [
      %{issue | severity: expected(issue.rule, issue.category, overrides)}
      | attached(rest, overrides)
    ]
  end

  def listed?(_severity, []), do: false
  def listed?(severity, [head | rest]), do: severity === head or listed?(severity, rest)

  def proper?([]), do: true
  def proper?([_ | rest]), do: proper?(rest)
  def proper?(_), do: false

  test "the policy agrees with the references on the BEAM" do
    issue = %Issue{rule: :WIRE_VAR_FIELD_ADDED, category: :wire, message: "m", path: "p"}
    assert Policy.apply([issue], %{}) == attached([issue], %{})

    assert Policy.apply([issue], %{WIRE_VAR_FIELD_ADDED: :error}) ==
             attached([issue], %{WIRE_VAR_FIELD_ADDED: :error})

    assert expected(:DOC_FIELD_DOC_CHANGED, :docs, %{}) == :warning
    assert Policy.blocking?(%{issue | severity: :info}, [:error, :info])
  end

  laws "breaking policy", options: [maxRecDepth: 8192] do
    prelude "lean"
    postlude("breaking_policy_lean")
    cutoff_impls(Enumerable, except: [List])

    law severities_follow_overrides_then_documented_defaults(rule, category, overrides),
      requires: is_map(overrides),
      ensures:
        Policy.severity_for(rule, category, overrides) === expected(rule, category, overrides),
      proof: ~LEAN"""
      cases overrides
      case map pairs =>
        simp only [«severities_follow_overrides_then_documented_defaults:ensures/3»,
          GridCodecProofs.BreakingPolicy.severity]
        cases result : «expected/3» rule category (.map pairs)
        case ok value => simp [Erlang.erlang.«=:=/2_self»]
        case error =>
          simp only [«expected/3», GridCodecProofs.BreakingPolicy.get_map, Lynx.Except.ok_bind] at result
          split at result <;> (try simp only [«default/2»] at result) <;> (try split at result) <;>
            simp at result
      all_goals simp [«severities_follow_overrides_then_documented_defaults:requires/3»,
        Erlang.erlang.«is_map/1», Lynx.Term.true] at requires
      """

    law applying_the_policy_only_sets_severities(issues, overrides),
      requires: is_map(overrides) and issues?(issues),
      ensures: Policy.apply(issues, overrides) === attached(issues, overrides),
      proof: ~LEAN"""
      cases overrides
      case map pairs =>
        simp only [«applying_the_policy_only_sets_severities:requires/2», Erlang.erlang.«is_map/1»]
          at requires
        refine ⟨0, fun depth _ => ?_⟩
        simp only [Lynx.apply]
        exact GridCodecProofs.BreakingPolicy.applyLaw depth pairs issues requires
      all_goals simp [«applying_the_policy_only_sets_severities:requires/2», Erlang.erlang.«is_map/1»,
        Lynx.Term.true] at requires
      """

    law issues_block_exactly_on_listed_severities(issue, fail_on),
      requires: is_struct(issue, Issue) and is_map_key(issue, :severity) and proper?(fail_on),
      ensures: Policy.blocking?(issue, fail_on) === listed?(issue.severity, fail_on),
      proof: ~LEAN"""
      refine ⟨0, fun depth _ => ?_⟩
      simp only [Lynx.apply]
      exact GridCodecProofs.BreakingPolicy.blockingLaw _ issue fail_on requires
      """
  end
end
