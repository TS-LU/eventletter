defmodule KeilaWeb.PollView do
  use KeilaWeb, :view

  alias Keila.Events.Emails
  alias Keila.Polls.{Option, Poll}
  alias KeilaWeb.EventView

  @doc """
  Turns the form parameters into parameters for `Keila.Polls`: local times
  in the poll's time zone become UTC, empty option rows are dropped.

  Returns `{:error, :invalid_form}` when the date rows do not have the shape
  the form sends: numbered rows with text fields.
  """
  def parse_params(params) do
    tz = params["time_zone"] || "Europe/Luxembourg"

    with {:ok, rows} <- option_rows_from_params(Map.get(params, "options", %{})) do
      options =
        rows
        |> Enum.map(&parse_option(&1, tz))
        |> Enum.reject(&is_nil/1)

      {:ok,
       params
       |> Map.put("options", options)
       |> Map.put("closes_at", EventView.local_to_utc(params["closes_at_local"], tz, false))}
    end
  end

  @row_fields ["id", "date", "start", "end", "all_day"]

  defp option_rows_from_params(rows) when is_map(rows) do
    rows
    |> Enum.reduce_while([], fn {index, row}, acc ->
      with {number, ""} <- Integer.parse(index),
           true <- valid_row?(row) do
        {:cont, [{number, row} | acc]}
      else
        _ -> {:halt, :error}
      end
    end)
    |> case do
      :error -> {:error, :invalid_form}
      rows -> {:ok, rows |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1))}
    end
  end

  defp option_rows_from_params(_rows), do: {:error, :invalid_form}

  defp valid_row?(row) when is_map(row) do
    Enum.all?(@row_fields, fn field -> is_nil(row[field]) or is_binary(row[field]) end)
  end

  defp valid_row?(_row), do: false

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

  @doc """
  Values for the option rows of the form: id, date, start, end, all day and
  whether the option already has answers.
  """
  def option_rows(changeset, answered_option_ids \\ MapSet.new()) do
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
        all_day: option.all_day,
        answered: MapSet.member?(answered_option_ids, option.id)
      }
    end)
  end

  @doc """
  One date row of the poll form. `index` is a number, or `"__INDEX__"` in the
  row template that the date-row script copies (ADR 0011, step 3).
  """
  def date_row(assigns) do
    ~H"""
    <div class="flex flex-col gap-1 p-2 rounded bg-gray-800" data-poll-row>
      <div class="grid gap-2 grid-cols-2 sm:grid-cols-4 items-end">
        <%= if @row.id do %>
          <input type="hidden" name={"poll[options][#{@index}][id]"} value={@row.id} />
        <% end %>
        <label class="flex flex-col text-sm text-gray-300">
          <span>
            {dgettext("polls", "Date")}
            <span class="text-gray-400" data-poll-weekday></span>
          </span>
          <input
            type="date"
            name={"poll[options][#{@index}][date]"}
            value={@row.date}
            class="text-black"
            data-poll-field="date"
          />
        </label>
        <label class="flex flex-col text-sm text-gray-300">
          {dgettext("polls", "Start")}
          <input
            type="time"
            name={"poll[options][#{@index}][start]"}
            value={@row.start}
            class="text-black"
            data-poll-field="start"
          />
        </label>
        <label class="flex flex-col text-sm text-gray-300">
          {dgettext("polls", "End (optional)")}
          <input
            type="time"
            name={"poll[options][#{@index}][end]"}
            value={@row.end}
            class="text-black"
            data-poll-field="end"
          />
        </label>
        <label class="flex items-center gap-2 text-sm text-gray-300 pb-2">
          <input
            type="checkbox"
            name={"poll[options][#{@index}][all_day]"}
            value="true"
            checked={@row.all_day}
            data-poll-field="all_day"
          />
          {dgettext("polls", "Whole day")}
        </label>
      </div>
      <%= if @row[:answered] do %>
        <p class="text-sm text-gray-400">
          {dgettext(
            "polls",
            "This date already has answers, so its time cannot be changed. To offer another time, add a new date."
          )}
        </p>
      <% end %>
      <div class="flex flex-wrap gap-4 text-sm" hidden data-poll-js>
        <button type="button" class="underline" data-poll-action="copy">
          {dgettext("polls", "Copy row")}
        </button>
        <button type="button" class="underline" data-poll-action="time-for-all">
          {dgettext("polls", "Use this time for all rows")}
        </button>
        <button type="button" class="underline" data-poll-action="remove">
          {dgettext("polls", "Remove")}
        </button>
        <span class="text-amber-300" data-poll-warning></span>
      </div>
    </div>
    """
  end

  @doc "Weekdays for the series helper, Monday first, as `{name, ISO day number}`."
  def weekday_options do
    for day <- 1..7, do: {KeilaWeb.PublicPollView.weekday_name(day), day}
  end

  @doc "\"More options\" is open when a setting there needs attention."
  def more_options_open?(changeset) do
    is_nil(Ecto.Changeset.get_field(changeset, :sender_id)) or
      Enum.any?(changeset.errors, fn {field, _} ->
        field in [:sender_id, :language, :time_zone, :template_id, :signatur]
      end)
  end

  @doc "True if one of the option rows did not validate."
  def options_invalid?(%Ecto.Changeset{action: nil}), do: false

  def options_invalid?(changeset) do
    changeset.changes
    |> Map.get(:options, [])
    |> Enum.flat_map(& &1.errors)
    |> Enum.any?(fn {_field, {_message, meta}} -> meta[:validation] != :answered end)
  end

  @doc "True if the time of an option with answers was changed."
  def options_answered?(%Ecto.Changeset{action: nil}), do: false

  def options_answered?(changeset) do
    changeset.changes
    |> Map.get(:options, [])
    |> Enum.flat_map(& &1.errors)
    |> Enum.any?(fn {_field, {_message, meta}} -> meta[:validation] == :answered end)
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

  @doc """
  The date shown on a poll card: the chosen date of a closed poll, else the
  best date so far with the number of other dates that are just as good.
  """
  def card_date(%Poll{chosen_option_id: chosen} = poll, _best) when not is_nil(chosen) do
    case Enum.find(poll.options, &(&1.id == chosen)) do
      nil -> nil
      option -> {:chosen, option}
    end
  end

  def card_date(%Poll{} = poll, [_ | _] = best) do
    case Enum.filter(poll.options, &(to_string(&1.id) in best)) do
      [first | rest] -> {:best, first, length(rest)}
      [] -> nil
    end
  end

  def card_date(_poll, _best), do: nil

  def state_label(:draft), do: dgettext("polls", "Draft")
  def state_label(:open), do: dgettext("polls", "Running")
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

  def error_message(:invalid_form),
    do: dgettext("polls", "The form could not be read. Please enter the dates again.")

  def error_message(:poll_closed), do: dgettext("polls", "The poll is closed.")
  def error_message(:unknown_option), do: dgettext("polls", "Please choose one of the dates.")

  def error_message(:no_chosen_option),
    do: dgettext("polls", "Close the poll with a chosen date first.")

  def error_message(:event_exists), do: dgettext("polls", "The event has already been created.")

  def error_message(:event_invited),
    do:
      dgettext(
        "polls",
        "The invitation of the event has already gone out. Change the date on the event page."
      )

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

  def error_message(:no_recipients),
    do: dgettext("polls", "Nobody is waiting for an invitation. Add invitees first.")

  def error_message(:closes_in_past),
    do: dgettext("polls", "The closing time has passed. Choose a later one first.")

  def error_message({:rendering_failed, _}),
    do: dgettext("polls", "The email could not be rendered. Please check the template.")

  def error_message(_), do: dgettext("polls", "The action could not be completed.")

  @doc "Text of a note in the check before sending."
  def check_note(:no_closing_time),
    do: dgettext("polls", "There is no closing time, so no reminder goes out.")

  def check_note(:dates_in_past), do: dgettext("polls", "Some dates are in the past.")

  def check_note(:inactive_skipped),
    do: dgettext("polls", "Unsubscribed or unreachable invitees get no email.")

  @doc "Label of a previewed email kind."
  def kind_label(:invitation), do: dgettext("polls", "Invitation")
  def kind_label(:reminder), do: dgettext("polls", "Reminder")

  def width_label(:desktop), do: dgettext("polls", "Computer")
  def width_label(:phone), do: dgettext("polls", "Phone")

  def frame_width(:phone), do: "max-width: 390px"
  def frame_width(:desktop), do: "max-width: 100%"

  defdelegate language_options, to: EventView
  defdelegate time_zone_options, to: EventView
  defdelegate sender_options(senders), to: EventView
  defdelegate template_options(templates), to: EventView
end
