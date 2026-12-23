defmodule KeilaWeb.PublicPollView do
  use KeilaWeb, :view

  def format_option(option, poll),
    do: Keila.Polls.OptionText.text(option, poll)

  @doc "How many places of an option are free, or `nil` without a limit."
  def places_left(%{capacity: nil}, _taken), do: nil

  def places_left(option, taken),
    do: max(option.capacity - Map.get(taken, to_string(option.id), 0), 0)

  @doc "Whether the person sees the numbers and names of the others."
  def results_visible?(%{results_hidden: true}, _participant, true = _open?), do: false

  def results_visible?(_poll, participant, open?),
    do: not is_nil(participant.answered_at) or not open?

  @doc """
  The text "3 of 8 dates answered", split where the first number belongs: the page
  counts it with CSS while people choose, so it works without JavaScript.
  """
  def progress_parts(total) do
    marker = "\u{E000}"

    [before, rest] =
      "polls"
      |> dgettext("%{answered} of %{total} dates answered", answered: marker, total: total)
      |> String.split(marker, parts: 2)

    {before, rest}
  end

  def answer_label(:yes), do: dgettext("polls", "Yes")
  def answer_label(:maybe), do: dgettext("polls", "If need be")
  def answer_label(:no), do: dgettext("polls", "No")
  def answer_label(nil), do: dgettext("polls", "Not answered")

  @doc "The answers people can choose from in a date poll."
  defdelegate answer_values(poll), to: Keila.Polls.Poll, as: :answers

  @doc "Symbol of an answer, shown next to its text and in the grid."
  def answer_symbol(:yes), do: "✓"
  def answer_symbol(:maybe), do: "~"
  def answer_symbol(:no), do: "✗"
  def answer_symbol(_), do: "–"

  @doc "Classes of an answer button: neutral, and coloured once it is chosen."
  def answer_button_class(value) do
    base =
      "flex items-center justify-center gap-2 min-h-12 min-w-0 px-2 py-3 rounded-lg " <>
        "border-2 break-words font-semibold text-center bg-white peer-focus-visible:ring-4 " <>
        "peer-focus-visible:ring-blue-300 peer-disabled:opacity-70 peer-enabled:cursor-pointer"

    colour =
      case value do
        :yes ->
          "border-green-600 text-green-800 peer-checked:bg-green-700 peer-checked:text-white"

        :maybe ->
          "border-amber-500 text-amber-800 peer-checked:bg-amber-400 peer-checked:text-gray-900"

        :no ->
          "border-red-600 text-red-800 peer-checked:bg-red-600 peer-checked:text-white"
      end

    base <> " " <> colour
  end

  @doc "Classes of a cell in the grid of answers."
  def answer_cell_class(:yes), do: "bg-green-100 text-green-900"
  def answer_cell_class(:maybe), do: "bg-amber-100 text-amber-900"
  def answer_cell_class(:no), do: "bg-red-50 text-red-900"
  def answer_cell_class(_), do: "text-gray-500"

  @doc """
  The dates of a poll for the calendar-style list: a list of
  `{month, [date]}` with a new month whenever the month changes. Each date
  is a map with the option, its id, weekday, day of the month, date and time.
  """
  def calendar(poll) do
    poll.options
    |> Enum.map(&calendar_date(&1, poll))
    |> Enum.chunk_by(& &1.month)
    |> Enum.map(fn [first | _] = dates -> {first.month, dates} end)
  end

  defp calendar_date(option, poll) do
    starts = shift(option.starts_at, poll.time_zone)
    ends = option.ends_at && shift(option.ends_at, poll.time_zone)

    %{
      option: option,
      id: to_string(option.id),
      month: month(starts.month) <> " " <> to_string(starts.year),
      weekday: starts |> Date.day_of_week() |> weekday_name(),
      day: to_string(starts.day),
      date: Calendar.strftime(starts, "%d.%m.%Y"),
      time: time_text(option, starts, ends),
      text: format_option(option, poll)
    }
  end

  defp time_text(option, starts, ends) do
    same_day? =
      is_nil(ends) or Date.compare(DateTime.to_date(starts), DateTime.to_date(ends)) == :eq

    cond do
      option.all_day and same_day? -> dgettext("polls", "All day")
      not same_day? -> nil
      is_nil(ends) -> Calendar.strftime(starts, "%H:%M")
      true -> Calendar.strftime(starts, "%H:%M") <> " – " <> Calendar.strftime(ends, "%H:%M")
    end
  end

  defp shift(datetime, tz) do
    case DateTime.shift_zone(datetime, tz) do
      {:ok, local} -> local
      _ -> datetime
    end
  end

  defp capitalize_first(<<first::utf8, rest::binary>>), do: String.upcase(<<first::utf8>>) <> rest
  defp capitalize_first(text), do: text

  @doc "Name of the weekday (1 = Monday), with a capital first letter."
  def weekday_name(day), do: day |> weekday() |> capitalize_first()

  defp weekday(1), do: dgettext("events", "Monday")
  defp weekday(2), do: dgettext("events", "Tuesday")
  defp weekday(3), do: dgettext("events", "Wednesday")
  defp weekday(4), do: dgettext("events", "Thursday")
  defp weekday(5), do: dgettext("events", "Friday")
  defp weekday(6), do: dgettext("events", "Saturday")
  defp weekday(7), do: dgettext("events", "Sunday")

  @doc "Name of the month (1 = January)."
  def month_name(month), do: month(month)

  defp month(1), do: dgettext("polls", "January")
  defp month(2), do: dgettext("polls", "February")
  defp month(3), do: dgettext("polls", "March")
  defp month(4), do: dgettext("polls", "April")
  defp month(5), do: dgettext("polls", "May")
  defp month(6), do: dgettext("polls", "June")
  defp month(7), do: dgettext("polls", "July")
  defp month(8), do: dgettext("polls", "August")
  defp month(9), do: dgettext("polls", "September")
  defp month(10), do: dgettext("polls", "October")
  defp month(11), do: dgettext("polls", "November")
  defp month(12), do: dgettext("polls", "December")

  def person_name(%{contact: contact}) do
    case String.trim("#{contact.first_name} #{contact.last_name}") do
      "" -> dgettext("polls", "Someone")
      name -> name
    end
  end

  def names_with(people, option_id, answer) do
    for {participant, answers} <- people,
        Map.get(answers, to_string(option_id)) == answer,
        do: person_name(participant)
  end

  @doc "The people of the grid, with the person who opened the page first."
  def own_row_first(people, participant) do
    {own, others} = Enum.split_with(people, fn {p, _answers} -> p.id == participant.id end)
    own ++ others
  end

  @doc "What went wrong, for a person who may have answered before."
  def error_message(:maybe_not_offered, participant) do
    saved =
      if participant.answered_at,
        do: dgettext("polls", "Your change has not been saved yet."),
        else: dgettext("polls", "Nothing was saved yet.")

    Enum.join(
      [
        KeilaWeb.PollView.maybe_not_offered(),
        saved,
        KeilaWeb.PollView.choose_marked_dates()
      ],
      " "
    )
  end

  def error_message(reason, _participant), do: error_message(reason)

  def error_message(:poll_closed), do: dgettext("polls", "This poll no longer accepts answers.")

  def error_message(:other_person),
    do:
      dgettext(
        "polls",
        "This page was opened for another invitation in the meantime, or it is too old. Nothing was saved. Please check the answers below and save again."
      )

  def error_message(:options_changed),
    do:
      dgettext(
        "polls",
        "The dates of this poll have changed since the page was loaded. Nothing was saved. Please check the dates below and save again."
      )

  def error_message(:nothing_chosen), do: dgettext("polls", "Please choose an option.")

  def error_message(:too_many_choices),
    do: dgettext("polls", "You chose more options than allowed.")

  def error_message(:option_full),
    do: dgettext("polls", "This option is full. Please choose another one.")

  def error_message(:removed),
    do: dgettext("polls", "This invitation has been withdrawn.")

  def error_message(_), do: dgettext("polls", "Your answers could not be saved.")

  @doc """
  The link to the online meeting as the answer page shows it: not for an
  archived poll, and not once the fixed date is over.
  """
  def online_meeting_url(%{state: :archived}), do: nil

  def online_meeting_url(poll) do
    chosen = Enum.find(poll.options, &(&1.id == poll.chosen_option_id))

    unless chosen && over?(chosen, poll.time_zone), do: poll.online_meeting_url
  end

  # A date without an end lasts until the end of its day.
  defp over?(%{starts_at: nil}, _time_zone), do: false

  defp over?(%{all_day: false, ends_at: %DateTime{} = ends_at}, _time_zone),
    do: DateTime.compare(ends_at, Keila.Events.OnlineMeeting.cutoff()) == :lt

  defp over?(option, time_zone) do
    local = DateTime.shift_zone!(option.ends_at || option.starts_at, time_zone)
    day_after = local |> DateTime.to_date() |> Date.add(1)

    midnight =
      case DateTime.new(day_after, ~T[00:00:00], time_zone) do
        {:ok, midnight} -> midnight
        {:ambiguous, first, _second} -> first
        {:gap, _before, just_after} -> just_after
      end

    DateTime.compare(midnight, Keila.Events.OnlineMeeting.cutoff()) == :lt
  end
end
