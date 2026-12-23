defmodule Keila.Polls.OpenTable do
  @moduledoc """
  The answers to an open date poll as a table for organisers. It holds names, so
  its first row says by when the file has to be deleted: on the day on which the
  answers are deleted here. Addresses are left out.
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Polls
  alias Keila.Polls.{Open, OpenSettings, Poll}

  @doc "The rows of the table. From the deletion date on it has no answers."
  @spec rows(Poll.t(), OpenSettings.t()) :: [[term()]]
  def rows(%Poll{} = poll, %OpenSettings{} = settings) do
    option_ids = Enum.map(poll.options, & &1.id)
    totals = Polls.totals(poll)

    people =
      for response <- Open.list_responses(poll) do
        answers = Map.new(response.votes, &{&1.option_id, &1.answer})

        [response.name, DateTime.to_iso8601(response.inserted_at)] ++
          Enum.map(option_ids, &answers[&1])
      end

    total_rows =
      for answer <- Poll.answers(poll) do
        ["total_#{answer}", nil] ++
          Enum.map(option_ids, &get_in(totals, [to_string(&1), answer]))
      end

    [[delete_note(poll, settings)], ["name", "answered_at"] ++ Polls.option_labels(poll)] ++
      people ++ total_rows
  end

  @doc "The sentence that says by when a downloaded list has to be deleted."
  @spec delete_note(Poll.t(), OpenSettings.t()) :: String.t()
  def delete_note(poll, settings) do
    dgettext("polls", "Delete this file by %{date}.",
      date: day(Open.delete_after(poll, settings), poll)
    )
  end

  @doc "The day of a time in the time zone of the poll, without the weekday."
  @spec day(DateTime.t(), Poll.t()) :: String.t()
  def day(%DateTime{} = time, %Poll{time_zone: time_zone}),
    do: time |> DateTime.shift_zone!(time_zone) |> Calendar.strftime("%d.%m.%Y")
end
