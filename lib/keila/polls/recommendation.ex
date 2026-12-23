defmodule Keila.Polls.Recommendation do
  @moduledoc """
  Says why a date of a date poll is the best one so far.

  The rule is the one of `Keila.Polls.best_option_ids/2`: most `yes`, then
  most `yes` plus `maybe`. This module only names what decided. It works on
  the result of `Keila.Polls.totals/1`, so it never sees the numbers of an
  anonymous poll that may not be shown.
  """

  alias Keila.Polls
  alias Keila.Polls.Poll

  @type totals :: %{String.t() => %{atom() => non_neg_integer()}}

  @typedoc """
  What decided:

    * `{:most_yes, yes, next}` – more `yes` than the next best date
    * `{:more_maybe, maybe, next}` – as many `yes`, but more `maybe`
    * `{:only_maybe, maybe}` – no date has a `yes`, this one has most `maybe`
    * `{:tie, count}` – several dates are equally good
    * `nil` – the poll has only one date
  """
  @type reason ::
          {:most_yes, pos_integer(), non_neg_integer()}
          | {:more_maybe, pos_integer(), non_neg_integer()}
          | {:only_maybe, pos_integer()}
          | {:tie, pos_integer()}
          | nil

  @type t :: %{
          options: [Polls.Option.t()],
          totals: %{atom() => non_neg_integer()},
          reason: reason(),
          complete?: boolean()
        }

  @doc """
  The best dates of a poll, in the order of its dates, with the numbers and
  the reason. `complete?` is false when dates without numbers were left out.

  Returns `nil` for other kinds of polls, while nobody answered `yes` or
  `maybe`, and when only one of several dates has numbers: then there is
  nothing to compare.
  """
  @spec explain(Poll.t(), totals()) :: t() | nil
  def explain(%Poll{kind: :date} = poll, totals) do
    best_ids = Polls.best_option_ids(poll, totals)

    if best_ids == [] do
      nil
    else
      best = totals[hd(best_ids)]

      %{
        options: Enum.filter(poll.options, &(to_string(&1.id) in best_ids)),
        totals: best,
        reason: reason(best, best_ids, totals),
        complete?: map_size(totals) == length(poll.options)
      }
    end
  end

  def explain(%Poll{}, _totals), do: nil

  @doc """
  Compares one date with the best one, for the page where it is chosen.

  Returns the reason if the date is a best one, else
  `{:other, option, :yes | :maybe, best, own}` with the first better date and
  the numbers that decide. `nil` when there is nothing to say.
  """
  @spec compare(Poll.t(), totals(), Polls.Option.t()) ::
          reason() | {:other, Polls.Option.t(), :yes | :maybe, integer(), integer()}
  def compare(%Poll{} = poll, totals, option) do
    own = totals[to_string(option.id)]
    best = explain(poll, totals)

    cond do
      is_nil(own) or is_nil(best) ->
        nil

      Enum.any?(best.options, &(&1.id == option.id)) ->
        best.reason

      best.totals.yes > own.yes ->
        {:other, hd(best.options), :yes, best.totals.yes, own.yes}

      true ->
        {:other, hd(best.options), :maybe, best.totals.maybe, own.maybe}
    end
  end

  defp reason(_best, [_, _ | _] = ids, _totals), do: {:tie, length(ids)}

  defp reason(best, [id], totals) do
    others = totals |> Map.delete(id) |> Map.values()

    case Enum.max_by(others, &{&1.yes, &1.maybe}, fn -> nil end) do
      nil -> nil
      _next when best.yes == 0 -> {:only_maybe, best.maybe}
      %{yes: yes} when best.yes > yes -> {:most_yes, best.yes, yes}
      %{maybe: maybe} -> {:more_maybe, best.maybe, maybe}
    end
  end
end
