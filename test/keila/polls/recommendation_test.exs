defmodule Keila.Polls.RecommendationTest do
  @moduledoc "Why a date is the best one: the sentences and what they are based on."
  use ExUnit.Case, async: true

  alias Keila.Polls.{Option, Poll, Recommendation}
  alias KeilaWeb.PollView

  defp poll(count, attrs \\ %{}) do
    options =
      for n <- 1..count,
          do: %Option{id: n, starts_at: DateTime.new!(Date.new!(2099, 3, n), ~T[18:00:00])}

    struct!(%Poll{kind: :date, state: :open, time_zone: "Etc/UTC", options: options}, attrs)
  end

  # `{yes, maybe, no}` per date; `nil` for a date without numbers
  defp totals(counts) do
    for {{yes, maybe, no}, n} <- Enum.with_index(counts, 1),
        into: %{},
        do: {to_string(n), %{yes: yes, maybe: maybe, no: no}}
  end

  defp text(poll, counts) do
    recommendation = Recommendation.explain(poll, totals(counts))
    PollView.comparison_text(recommendation.reason, poll)
  end

  defp compared(poll, counts, n) do
    option = Enum.at(poll.options, n - 1)
    PollView.comparison_text(Recommendation.compare(poll, totals(counts), option), poll)
  end

  test "more yes than the next best date" do
    counts = [{5, 3, 1}, {7, 1, 1}, {2, 0, 7}]
    assert text(poll(3), counts) == "Most yes: 7. The next best date has 5."

    assert %{options: [%{id: 2}], complete?: true} =
             Recommendation.explain(poll(3), totals(counts))
  end

  test "as many yes, more if need be" do
    assert text(poll(3), [{5, 1, 3}, {5, 2, 2}, {4, 5, 0}]) ==
             "As many yes as the next best date, but more “if need be”: 2 instead of 1."
  end

  test "no yes at all" do
    assert text(poll(2), [{0, 1, 4}, {0, 3, 2}]) ==
             "No date has a yes. This one has the most “if need be”: 3."
  end

  test "dates that are equally good are listed in the order of the poll" do
    counts = [{4, 1, 2}, {1, 1, 5}, {4, 1, 0}]
    recommendation = Recommendation.explain(poll(3), totals(counts))
    assert Enum.map(recommendation.options, & &1.id) == [1, 3]
    assert text(poll(3), counts) == "2 dates are equally good."
    # Their "no" can differ and does not decide
    assert PollView.recommendation_totals(poll(3), recommendation) == "Yes: 4 · If need be: 1"
    assert PollView.recommendation_title(poll(3), recommendation.options) == "Best dates so far"
  end

  test "a poll with a single date shows its numbers without a reason" do
    recommendation = Recommendation.explain(poll(1, state: :closed), totals([{2, 0, 1}]))
    assert recommendation.reason == nil

    assert PollView.recommendation_title(%Poll{state: :closed}, recommendation.options) ==
             "Best date"

    assert PollView.recommendation_totals(poll(1), recommendation) ==
             "Yes: 2 · If need be: 0 · No: 1"

    assert PollView.recommendation_totals(poll(1, allow_maybe: false), recommendation) ==
             "Yes: 2 · No: 1"
  end

  test "numbers follow the punctuation of the language" do
    recommendation = Recommendation.explain(poll(1), totals([{2, 0, 1}]))

    Gettext.with_locale(KeilaWeb.Gettext.Backend, "fr", fn ->
      assert PollView.recommendation_totals(poll(1, allow_maybe: false), recommendation) ==
               "Oui\u00A0: 2 · Non\u00A0: 1"
    end)
  end

  test "the time of a date is kept together" do
    assert PollView.split_time("Monday, 04.01.2027, 19:00 – 21:00") ==
             {"Monday, 04.01.2027, ", "19:00 – 21:00"}

    assert PollView.split_time("Monday, 04.01.2027") == {"Monday, 04.01.2027", nil}
  end

  test "nothing to recommend" do
    assert Recommendation.explain(poll(2), totals([{0, 0, 3}, {0, 0, 3}])) == nil
    assert Recommendation.explain(poll(2), %{}) == nil
    assert Recommendation.explain(poll(2, kind: :choice), totals([{3, 0, 0}, {1, 0, 0}])) == nil
  end

  test "dates without numbers are never compared" do
    # Only one of three dates has numbers: nothing to compare it with
    one = Map.take(totals([{3, 0, 0}]), ["1"])
    assert Recommendation.explain(poll(3), one) == nil
    assert Recommendation.compare(poll(3), one, hd(poll(3).options)) == nil

    two = totals([{3, 0, 0}, {2, 1, 0}])
    assert %{complete?: false, reason: {:most_yes, 3, 2}} = Recommendation.explain(poll(3), two)
    assert Recommendation.compare(poll(3), two, List.last(poll(3).options)) == nil
  end

  test "the date to choose is compared with the best one" do
    counts = [{5, 3, 1}, {7, 1, 1}, {7, 0, 2}]
    better = PollView.format_option(Enum.at(poll(3).options, 1), poll(3))

    assert compared(poll(3), counts, 1) == "#{better} has more yes: 7 instead of 5."

    assert compared(poll(3), counts, 3) ==
             "#{better} has as many yes, but more “if need be”: 1 instead of 0."

    assert compared(poll(3), counts, 2) ==
             "As many yes as the next best date, but more “if need be”: 1 instead of 0."
  end
end
