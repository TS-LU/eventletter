defmodule KeilaWeb.PollView do
  use KeilaWeb, :view

  alias Keila.Events.Emails
  alias Keila.Polls.{Option, Poll}
  alias KeilaWeb.EventView

  @doc """
  Turns the form parameters into parameters for `Keila.Polls`: local times
  in the poll's time zone become UTC, empty option rows are dropped.
  """
  def parse_params(params) do
    tz = params["time_zone"] || "Europe/Luxembourg"

    options =
      params
      |> Map.get("options", %{})
      |> Enum.sort_by(fn {index, _} -> index |> Integer.parse() |> elem(0) end)
      |> Enum.map(fn {_index, row} -> parse_option(row, tz) end)
      |> Enum.reject(&is_nil/1)

    params
    |> Map.put("options", options)
    |> Map.put("closes_at", EventView.local_to_utc(params["closes_at_local"], tz, false))
  end

  defp parse_option(%{"date" => date} = row, tz) when is_binary(date) and date != "" do
    start = row["start"] || ""
    all_day? = row["all_day"] in ["true", "on"] or start == ""
    end_time = row["end"] || ""

    %{
      "starts_at" =>
        EventView.local_to_utc(if(all_day?, do: date, else: date <> "T" <> start), tz, all_day?),
      "ends_at" =>
        if(all_day? or end_time == "",
          do: nil,
          else: EventView.local_to_utc(date <> "T" <> end_time, tz, false)
        ),
      "all_day" => all_day?
    }
    |> then(fn option ->
      if row["id"] in [nil, ""], do: option, else: Map.put(option, "id", row["id"])
    end)
  end

  defp parse_option(_row, _tz), do: nil

  @doc "Values for the option rows of the form: id, date, start, end, all day."
  def option_rows(changeset) do
    tz = Ecto.Changeset.get_field(changeset, :time_zone) || "Europe/Luxembourg"

    changeset
    |> Ecto.Changeset.get_field(:options)
    |> List.wrap()
    |> Enum.map(fn %Option{} = option ->
      starts = local(option.starts_at, tz)
      ends = local(option.ends_at, tz)

      %{
        id: option.id,
        date: starts && Calendar.strftime(starts, "%Y-%m-%d"),
        start: if(starts && not option.all_day, do: Calendar.strftime(starts, "%H:%M")),
        end: if(ends && not option.all_day, do: Calendar.strftime(ends, "%H:%M")),
        all_day: option.all_day
      }
    end)
  end

  @doc "True if one of the option rows did not validate."
  def options_invalid?(%Ecto.Changeset{action: nil}), do: false

  def options_invalid?(changeset) do
    changeset.changes
    |> Map.get(:options, [])
    |> Enum.any?(&(not &1.valid?))
  end

  def closes_at_value(changeset) do
    tz = Ecto.Changeset.get_field(changeset, :time_zone) || "Europe/Luxembourg"

    case local(Ecto.Changeset.get_field(changeset, :closes_at), tz) do
      nil -> nil
      local -> local |> DateTime.to_naive() |> NaiveDateTime.to_iso8601() |> String.slice(0, 16)
    end
  end

  defp local(%DateTime{} = dt, tz) do
    case DateTime.shift_zone(dt, tz) do
      {:ok, local} -> local
      _ -> dt
    end
  end

  defp local(_, _), do: nil

  def max_options, do: Poll.max_options()

  def format_option(%Option{} = option, %Poll{} = poll),
    do: Emails.format_span(option.starts_at, option.ends_at, option.all_day, poll.time_zone)

  def format_datetime(datetime, %Poll{} = poll),
    do: Emails.format_datetime(datetime, poll.time_zone)

  def state_label(:draft), do: dgettext("polls", "Draft")
  def state_label(:open), do: dgettext("polls", "Open")
  def state_label(:closed), do: dgettext("polls", "Closed")
  def state_label(:archived), do: dgettext("polls", "Archived")

  def answer_symbol(:yes), do: "✓"
  def answer_symbol(:maybe), do: "~"
  def answer_symbol(:no), do: "✗"
  def answer_symbol(nil), do: "–"

  def answer_label(:yes), do: dgettext("polls", "Yes")
  def answer_label(:maybe), do: dgettext("polls", "If need be")
  def answer_label(:no), do: dgettext("polls", "No")
  def answer_label(nil), do: dgettext("polls", "Not answered")

  def contact_name(nil), do: dgettext("polls", "Deleted contact")

  def contact_name(contact) do
    case String.trim("#{contact.first_name} #{contact.last_name}") do
      "" -> contact.email
      name -> name
    end
  end

  def editable?(%Poll{state: state}), do: state in [:draft, :open]

  @doc """
  The dates in the order of the results grid: by date (the order of the
  poll) or by agreement (most yes, then most yes and if need be).
  """
  def sorted_options(options, totals, "agreement") do
    Enum.sort_by(options, &agreement(&1, totals), :desc)
  end

  def sorted_options(options, _totals, _sort), do: options

  defp agreement(option, totals) do
    t = totals[to_string(option.id)]
    {t.yes, t.yes + t.maybe}
  end

  @doc "Classes of a cell in the results grid."
  def answer_cell_class(:yes), do: "bg-green-700 text-white"
  def answer_cell_class(:maybe), do: "bg-amber-500 text-gray-900"
  def answer_cell_class(:no), do: "bg-red-800 text-white"
  def answer_cell_class(_), do: "text-gray-500"

  @doc "Classes of an answer button on the page where organisers enter answers."
  def organiser_answer_class(:yes),
    do: "border-green-600 peer-checked:bg-green-700 peer-checked:text-white"

  def organiser_answer_class(:maybe),
    do: "border-amber-500 peer-checked:bg-amber-500 peer-checked:text-gray-900"

  def organiser_answer_class(:no),
    do: "border-red-700 peer-checked:bg-red-800 peer-checked:text-white"

  @doc "Number of invited people (with a contact) who have not answered yet."
  def unanswered_count(participants),
    do: Enum.count(participants, &(&1.contact && is_nil(&1.answered_at)))

  @doc "Names of the people with the given answer to an option, for the phone cards."
  def names_with(participants, answers, option, answer) do
    id = to_string(option.id)

    for p <- participants,
        p.contact,
        Map.get(Map.get(answers, p.id, %{}), id) == answer,
        do: contact_name(p.contact)
  end

  @doc "Whether organisers can enter answers for invited people."
  def can_enter_answers?(%Poll{} = poll),
    do: not poll.anonymous and Keila.Polls.accepts_answers?(poll)

  def error_message(:no_options), do: dgettext("polls", "Add at least one date first.")
  def error_message(:poll_closed), do: dgettext("polls", "The poll is closed.")
  def error_message(:unknown_option), do: dgettext("polls", "Please choose one of the dates.")

  def error_message(:no_chosen_option),
    do: dgettext("polls", "Close the poll with a chosen date first.")

  def error_message(:event_exists), do: dgettext("polls", "The event has already been created.")

  def error_message(:answered),
    do: dgettext("polls", "People who answered cannot be removed.")

  def error_message(:invalid_state),
    do: dgettext("polls", "This is not possible in the current state of the poll.")

  def error_message(:not_found), do: dgettext("polls", "The entry was not found.")

  def error_message(:poll_not_open),
    do: dgettext("polls", "Invitations can only be sent while the poll is open for answers.")

  def error_message(:anonymous),
    do: dgettext("polls", "This is not possible in an anonymous poll.")

  def error_message(:no_sender),
    do: dgettext("polls", "Please choose a sender for this poll first.")

  def error_message(_), do: dgettext("polls", "The action could not be completed.")

  defdelegate language_options, to: EventView
  defdelegate time_zone_options, to: EventView
  defdelegate sender_options(senders), to: EventView
  defdelegate template_options(templates), to: EventView
end
