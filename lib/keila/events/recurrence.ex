defmodule Keila.Events.Recurrence do
  @moduledoc """
  Dates of a series (ADR 0006), without any database access.

  Rules, counted from the first date:

  - `:weekly`: every `interval` weeks on the weekday of the first date
  - `:monthly_day`: every `interval` months on the day of the month of the
    first date; months without that day (for example the 31st) are left out
  - `:monthly_weekday`: every `interval` months on the n-th weekday of the
    month (`weekday_ordinal` 1 to 4, or -1 for the last one)
  - `:yearly`: every `interval` years on the date of the first date; the 29th
    of February only occurs in leap years

  The series ends after `until` or after `count` dates. Left-out dates do not
  count towards `count`.
  """

  alias Keila.Events.Series

  # Upper bound of rule steps, so that a rule can never loop forever.
  @max_steps 5_000

  @doc """
  The dates of the series from the first date up to and including `to`, in
  order.
  """
  @spec dates(Series.t(), Date.t()) :: [Date.t()]
  def dates(%Series{} = series, %Date{} = to) do
    0
    |> Stream.iterate(&(&1 + 1))
    |> Stream.take(@max_steps)
    |> Stream.map(&step(series, &1))
    |> Stream.reject(&is_nil/1)
    |> Stream.take_while(&(Date.compare(&1, to) != :gt))
    |> Stream.take_while(&(is_nil(series.until) or Date.compare(&1, series.until) != :gt))
    |> then(fn stream -> if series.count, do: Stream.take(stream, series.count), else: stream end)
    |> Enum.to_list()
  end

  @doc "The n-th step of the rule, or `nil` if that step has no date."
  @spec step(Series.t(), non_neg_integer()) :: Date.t() | nil
  def step(%Series{frequency: :weekly, first_date: first, interval: interval}, k),
    do: Date.add(first, 7 * interval * k)

  def step(%Series{frequency: :monthly_day, first_date: first, interval: interval}, k) do
    {year, month} = add_months(first.year, first.month, interval * k)

    case Date.new(year, month, first.day) do
      {:ok, date} -> date
      _ -> nil
    end
  end

  def step(%Series{frequency: :monthly_weekday} = series, k) do
    %Series{first_date: first, interval: interval, weekday_ordinal: ordinal} = series
    {year, month} = add_months(first.year, first.month, interval * k)
    nth_weekday(year, month, Date.day_of_week(first), ordinal)
  end

  def step(%Series{frequency: :yearly, first_date: first, interval: interval}, k) do
    case Date.new(first.year + interval * k, first.month, first.day) do
      {:ok, date} -> date
      _ -> nil
    end
  end

  @doc "Default ordinal of a date's weekday in its month: 1 to 4, or -1 (last) after the 28th."
  @spec weekday_ordinal(Date.t()) :: 1 | 2 | 3 | 4 | -1
  def weekday_ordinal(%Date{} = date) do
    if date.day > 28, do: -1, else: div(date.day - 1, 7) + 1
  end

  defp add_months(year, month, months) do
    index = year * 12 + (month - 1) + months
    {div(index, 12), rem(index, 12) + 1}
  end

  defp nth_weekday(year, month, weekday, -1) do
    last = Date.new!(year, month, Date.days_in_month(Date.new!(year, month, 1)))
    Date.add(last, -rem(Date.day_of_week(last) - weekday + 7, 7))
  end

  defp nth_weekday(year, month, weekday, n) when n in 1..4 do
    first = Date.new!(year, month, 1)
    offset = rem(weekday - Date.day_of_week(first) + 7, 7)
    Date.add(first, offset + 7 * (n - 1))
  end
end
