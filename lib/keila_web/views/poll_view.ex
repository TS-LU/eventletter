defmodule KeilaWeb.PollView do
  use KeilaWeb, :view

  import KeilaWeb.OpenPollScreens

  alias Keila.Events.Emails
  alias Keila.Polls.{Option, Poll}
  alias KeilaWeb.EventView

  @doc """
  Turns the form parameters into parameters for `Keila.Polls`: local times
  in the poll's time zone become UTC, empty option rows are dropped.

  Returns `{:error, :invalid_form}` when the rows do not have the shape the
  form sends: numbered rows with text fields. The rows of a choice have a
  text, those of a helper list a text and a date.
  """
  def parse_params(params, kind \\ :date) do
    tz = params["time_zone"] || "Europe/Luxembourg"

    with {:ok, rows} <- option_rows_from_params(Map.get(params, "options", %{})) do
      options =
        rows
        |> Enum.map(&parse_row(&1, tz, kind))
        |> Enum.reject(&is_nil/1)

      {:ok,
       params
       |> Map.put("options", options)
       |> Map.put("closes_at", EventView.local_to_utc(params["closes_at_local"], tz, false))}
    end
  end

  @row_fields ["id", "label", "capacity", "date", "start", "end", "all_day"]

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

  # Clearing the day of a saved shift removes it. A new task without a
  # day stays in the form so the required date can be highlighted.
  defp parse_row(row, _tz, :choice) do
    if present?(row["label"]), do: take_row(row, %{"label" => String.trim(row["label"])})
  end

  defp parse_row(row, tz, :helpers) do
    if present?(row["date"]) or (not present?(row["id"]) and present?(row["label"])) do
      option = parse_date(row, tz) || %{"starts_at" => nil}
      take_row(row, Map.put(option, "label", String.trim(row["label"] || "")))
    end
  end

  defp parse_row(row, tz, _date_or_vote) do
    case parse_date(row, tz) do
      nil -> nil
      option -> take_row(row, option)
    end
  end

  defp present?(value), do: is_binary(value) and String.trim(value) != ""

  defp take_row(row, option) do
    option = Map.put(option, "capacity", row["capacity"])
    if row["id"] in [nil, ""], do: option, else: Map.put(option, "id", row["id"])
  end

  defp parse_date(%{"date" => date} = row, tz) when is_binary(date) and date != "" do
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
  end

  defp parse_date(_row, _tz), do: nil

  @doc "The audience of a form, or `nil` when the form has no choice."
  def parse_audience("open"), do: :open
  def parse_audience("invited"), do: :invited
  def parse_audience(_value), do: nil

  @doc "The answer to the question about sensitive information, or `nil`."
  def parse_sensitive_answer(value),
    do: Enum.find(Keila.Polls.OpenSettings.sensitive_answers(), &(to_string(&1) == value))

  @doc """
  Switches off what an open date poll does not have. The fields are hidden in
  the form, but may still be sent.
  """
  def without_unavailable(params) do
    Map.merge(
      params,
      Map.new(
        ~w(anonymous show_names results_hidden allow_remarks reminders_enabled),
        &{&1, "false"}
      )
    )
  end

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
        label: option.label,
        capacity: option.capacity,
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
    <div
      class="evp-date flex flex-col gap-1 p-2 rounded bg-gray-800"
      data-poll-row
      data-editor-row
      data-answered={@row[:answered] && "true"}
    >
      <div :if={assigns[:helpers]} class="flex justify-start">
        <.drag_handle />
      </div>
      <div class="grid gap-2 grid-cols-2 sm:grid-cols-4 items-end">
        <label :if={assigns[:helpers]} class="flex flex-col text-sm text-gray-300 col-span-2">
          {dgettext("polls", "Task")}
          <input
            type="text"
            name={"poll[options][#{@index}][label]"}
            value={@row[:label]}
            maxlength="255"
            class="text-black"
          />
        </label>
        <%= if @row.id do %>
          <input type="hidden" name={"poll[options][#{@index}][id]"} value={@row.id} />
        <% end %>
        <label class="flex flex-col text-sm text-gray-300">
          <span>
            {if assigns[:helpers],
              do: dgettext("polls", "Day"),
              else: dgettext("polls", "Date")}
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
        <div :if={assigns[:helpers]} class="col-span-2">
          <.places name={"poll[options][#{@index}][capacity]"} value={@row[:capacity]} />
        </div>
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

  @doc "One row of the options of a choice: its text and, if wanted, its places."
  def choice_row(assigns) do
    ~H"""
    <div class="evp-row" data-choice-row data-editor-row>
      <input :if={@row.id} type="hidden" name={"poll[options][#{@index}][id]"} value={@row.id} />
      <.drag_handle />
      <label class="evp-row__text">
        <span class="sr-only">{dgettext("polls", "Option")}</span>
        <input
          type="text"
          name={"poll[options][#{@index}][label]"}
          value={@row.label}
          placeholder={dgettext("polls", "Option")}
          maxlength="255"
          class="text-black"
          data-choice-label
        />
      </label>
      <button
        type="button"
        class="evp-row__remove"
        hidden
        data-editor-js
        data-remove-row
        aria-label={dgettext("polls", "Remove")}
      >
        ×
      </button>
      <div class="evp-row__seats" data-seats>
        <.places name={"poll[options][#{@index}][capacity]"} value={@row.capacity} />
      </div>
    </div>
    """
  end

  defp drag_handle(assigns) do
    ~H"""
    <button
      type="button"
      class="evp-handle"
      hidden
      data-editor-js
      data-drag
      aria-label={dgettext("polls", "Drag to sort, or use the arrow keys")}
    >
      ⠿
    </button>
    """
  end

  # A number with buttons to count up and down; the field works on its own.
  defp places(assigns) do
    ~H"""
    <span class="evp-places">
      <span class="text-sm text-gray-300">{dgettext("polls", "Places")}</span>
      <button type="button" hidden data-editor-js data-step="-1" aria-label="−1">−</button>
      <input
        type="number"
        min="1"
        max="10000"
        name={@name}
        value={@value}
        placeholder="∞"
        aria-label={dgettext("polls", "Places")}
        class="text-black"
        data-places
      />
      <button type="button" hidden data-editor-js data-step="1" aria-label="+1">+</button>
    </span>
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
    |> Enum.any?(fn {_field, {_message, meta}} ->
      meta[:validation] != :answered
    end)
  end

  @doc "True if the time of an option with answers was changed."
  def options_answered?(%Ecto.Changeset{action: nil}), do: false

  def options_answered?(changeset) do
    changeset.changes
    |> Map.get(:options, [])
    |> Enum.flat_map(& &1.errors)
    |> Enum.any?(fn {_field, {_message, meta}} -> meta[:validation] == :answered end)
  end

  def places_too_low?(%Ecto.Changeset{action: nil}), do: false

  def places_too_low?(changeset) do
    changeset.changes
    |> Map.get(:options, [])
    |> Enum.flat_map(& &1.errors)
    |> Enum.any?(fn {_field, {_message, meta}} -> meta[:validation] == :below_taken end)
  end

  @doc "True if the poll as a whole was refused for this reason."
  def refused?(%Ecto.Changeset{errors: errors}, validation),
    do: Enum.any?(errors, fn {_field, {_message, meta}} -> meta[:validation] == validation end)

  @doc """
  Whether this anonymous poll still has a limit from an earlier version, which
  people have to be told about.
  """
  def anonymous_limit?(%Poll{anonymous: true, options: options}) when is_list(options),
    do: Enum.any?(options, & &1.capacity)

  def anonymous_limit?(%Poll{}), do: false

  def anonymous_limit_note do
    dgettext(
      "polls",
      "Places are limited here: “Full” shows while the poll is running and can reveal what a person chose."
    )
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
    do: Keila.Polls.OptionText.text(option, poll)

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

  @doc """
  The sentence that says why a date is the best one, or which date is better
  (see `Keila.Polls.Recommendation`). `nil` when there is nothing to compare.
  """
  def comparison_text(nil, _poll), do: nil

  def comparison_text({:most_yes, yes, next}, _poll),
    do:
      dgettext("polls", "Most yes: %{yes}. The next best date has %{next}.", yes: yes, next: next)

  def comparison_text({:more_maybe, maybe, next}, _poll),
    do:
      dgettext(
        "polls",
        "As many yes as the next best date, but more “if need be”: %{maybe} instead of %{next}.",
        maybe: maybe,
        next: next
      )

  def comparison_text({:only_maybe, maybe}, _poll),
    do:
      dgettext("polls", "No date has a yes. This one has the most “if need be”: %{maybe}.",
        maybe: maybe
      )

  def comparison_text({:tie, dates}, _poll),
    do: dgettext("polls", "%{dates} dates are equally good.", dates: dates)

  def comparison_text({:other, option, :yes, best, own}, poll),
    do:
      dgettext("polls", "%{date} has more yes: %{best} instead of %{own}.",
        date: format_option(option, poll),
        best: best,
        own: own
      )

  def comparison_text({:other, option, :maybe, best, own}, poll),
    do:
      dgettext(
        "polls",
        "%{date} has as many yes, but more “if need be”: %{best} instead of %{own}.",
        date: format_option(option, poll),
        best: best,
        own: own
      )

  @doc "A label with its value; French has a space before the colon."
  def labelled(label, value),
    do: dgettext("polls", "%{label}: %{value}", label: label, value: value)

  @doc "Splits the text of a date before its time, so that the time stays in one line."
  def split_time(text) do
    case Regex.run(~r/^(.*?)(\d\d:\d\d – \d\d:\d\d)$/u, text, capture: :all_but_first) do
      [day, time] -> {day, time}
      nil -> {text, nil}
    end
  end

  @doc "Heading above the best date or dates of a poll."
  def recommendation_title(%Poll{state: :open}, [_]), do: dgettext("polls", "Best date so far")
  def recommendation_title(%Poll{state: :open}, _), do: dgettext("polls", "Best dates so far")
  def recommendation_title(_poll, [_]), do: dgettext("polls", "Best date")
  def recommendation_title(_poll, _), do: dgettext("polls", "Best dates")

  @doc """
  The numbers of the best dates in words. Dates that are equally good can
  differ in their "no", which does not decide, so it is left out for them.
  """
  def recommendation_totals(poll, %{options: options, totals: totals}) do
    answers = if match?([_], options), do: Poll.answers(poll), else: Poll.answers(poll) -- [:no]
    Enum.map_join(answers, " · ", &labelled(answer_label(&1), totals[&1]))
  end

  @doc "Whether this answer from an earlier page has to be given again."
  def choose_again?(answer, %Poll{allow_maybe: allow_maybe}),
    do: to_string(answer) == "maybe" and not allow_maybe

  def maybe_not_offered,
    do: dgettext("polls", "“If need be” is no longer available in this poll.")

  def choose_marked_dates,
    do: dgettext("polls", "Please choose Yes or No for the marked dates and save again.")

  @doc "The answers of a date poll in words, for example `Yes, If need be, No`."
  def answers_text(poll),
    do: poll |> Poll.answers() |> Enum.map_join(", ", &answer_label/1)

  def poll_kind_label(:date), do: dgettext("polls", "Find a date")
  def poll_kind_label(:vote), do: dgettext("polls", "Vote")
  def poll_kind_label(:choice), do: dgettext("polls", "Choice")
  def poll_kind_label(:helpers), do: dgettext("polls", "Helper list")

  def kind_description(:date),
    do: dgettext("polls", "People say for each date whether they can come.")

  def kind_description(:vote), do: dgettext("polls", "Yes, no or abstain.")

  def kind_description(:choice),
    do: dgettext("polls", "People choose one or several of your options.")

  def kind_description(:helpers),
    do: dgettext("polls", "People sign up for tasks or shifts with limited places.")

  @doc "Short examples that tell the kinds apart in the form."
  def kind_examples(:date), do: [answer_label(:yes), answer_label(:maybe), answer_label(:no)]

  def kind_examples(:vote),
    do: [answer_label(:yes), answer_label(:no), dgettext("polls", "Abstain")]

  def kind_examples(:choice), do: [dgettext("polls", "Your own answers")]
  def kind_examples(:helpers), do: ["2 / 4"]

  @doc "The texts of the live preview in the form, as JSON for its script."
  def preview_texts(kind, allow_maybe \\ true) do
    Jason.encode!(%{
      kind: kind,
      allow_maybe: allow_maybe,
      untitled: dgettext("polls", "Title"),
      meeting: dgettext("polls", "Online meeting:"),
      open: dgettext("polls", "Open the meeting"),
      empty: "…",
      date: dgettext("polls", "Please mark for each date whether you can come."),
      one: dgettext("polls", "Please choose one."),
      many: dgettext("polls", "Please choose everything that applies."),
      helpers: dgettext("polls", "Please tick everything you can help with."),
      yes: answer_label(:yes),
      maybe: answer_label(:maybe),
      no: answer_label(:no),
      abstain: dgettext("polls", "Abstain"),
      places: dgettext("polls", "Places"),
      submit: dgettext("polls", "Save answers")
    })
  end

  @doc "What a vote is and is not, shown to organisers and participants."
  def vote_note,
    do:
      dgettext(
        "polls",
        "A vote here shows what people think. It is a binding decision only if your statutes allow online votes."
      )

  @doc "Why the numbers of an anonymous poll are not shown (yet)."
  # Named polls hide nothing. Only the answers to an open date poll are deleted.
  def hidden_result_note(%Poll{anonymous: false}),
    do: dgettext("polls", "The answers have been deleted.")

  def hidden_result_note(%Poll{state: state}) when state in [:closed, :archived],
    do:
      dgettext(
        "polls",
        "Fewer than %{count} answers. The result stays hidden so that nobody can be recognised.",
        count: Keila.Polls.min_anonymous_answers()
      )

  def hidden_result_note(%Poll{}),
    do:
      dgettext(
        "polls",
        "You will see the result once the poll is closed and at least %{count} people have answered.",
        count: Keila.Polls.min_anonymous_answers()
      )

  @doc """
  Whether the poll page offers to fix a date. A running anonymous poll shows no
  counts to choose by; it is closed first.
  """
  def fix_link?(%Poll{kind: :date, state: :closed}), do: true
  def fix_link?(%Poll{kind: :date, state: :open, anonymous: false}), do: true
  def fix_link?(%Poll{}), do: false

  @doc "The share of the answers of an option, in percent, for the result bars."
  def share(totals, id) do
    most = totals |> Map.values() |> Enum.map(& &1.yes) |> Enum.max(fn -> 0 end)
    if most == 0, do: 0, else: round(totals[id].yes * 100 / most)
  end

  # With limited places the bar shows how full an option is, otherwise how it
  # compares with the most chosen one.
  def bar_width(totals, id, capacity) when is_integer(capacity) and capacity > 0,
    do: min(100, round(totals[id].yes * 100 / capacity))

  def bar_width(totals, id, _capacity), do: share(totals, id)

  @doc "The state of an open date poll, which ends by itself at its closing time."
  def open_state_label(%Poll{state: :open} = poll) do
    if Keila.Polls.Open.ended?(poll), do: dgettext("polls", "Ended"), else: state_label(:open)
  end

  def open_state_label(%Poll{state: state}), do: state_label(state)

  @doc "Who can answer, as shown next to the state of an open date poll."
  def audience_label, do: dgettext("polls", "Anyone with the link")

  def state_label(:draft), do: dgettext("polls", "Draft")
  def state_label(:open), do: dgettext("polls", "Running")
  def state_label(:closed), do: dgettext("polls", "Closed")
  def state_label(:archived), do: dgettext("polls", "Archived")

  @doc """
  When the people and the answers of a poll are deleted, see
  `Keila.Polls.Retention`. Nothing while there is no date to tell.
  """
  def retention_note(assigns) do
    ~H"""
    <p :if={text = retention_text(@poll, @retention)} id="poll-retention" class="text-gray-300">
      {text}
    </p>
    """
  end

  defp retention_text(%Poll{answers_deleted_at: %DateTime{} = at} = poll, _retention),
    do:
      dgettext("polls", "The names and the answers were deleted on %{date}. The numbers stay.",
        date: Keila.Polls.OpenTable.day(at, poll)
      )

  defp retention_text(poll, %{delete_after: %DateTime{} = at}),
    do:
      dgettext("polls", "The names and the answers are deleted after %{date}. The numbers stay.",
        date: Keila.Polls.OpenTable.day(at, poll)
      )

  defp retention_text(%Poll{anonymous: true}, %{months: months}) do
    dngettext(
      "polls",
      "This anonymous poll has no end. Its answers are deleted %{count} month after you close it, not before.",
      "This anonymous poll has no end. Its answers are deleted %{count} months after you close it, not before.",
      months
    )
  end

  defp retention_text(_poll, _retention), do: nil

  @doc """
  The button that moves a closed or archived poll to the trash. `answers` is the
  number of stored answers, `open?` says whether it is an open date poll.
  """
  def delete_poll_button(assigns) do
    ~H"""
    <.form for={%{}} method="delete" action={@action} data-test="poll-delete">
      <button class="button button--text" data-confirm={delete_question(@poll, @answers, @open?)}>
        {render_icon(:trash)} {dgettext("polls", "Delete")}
      </button>
    </.form>
    """
  end

  defp delete_question(_poll, 0, _open?),
    do: dgettext("polls", "Delete this poll? It goes to the trash.")

  defp delete_question(_poll, answers, true) do
    dngettext(
      "polls",
      "Delete this poll with %{count} answer? The poll goes to the trash. The answer is deleted at once and cannot be restored.",
      "Delete this poll with %{count} answers? The poll goes to the trash. The answers are deleted at once and cannot be restored.",
      answers
    )
  end

  defp delete_question(poll, answers, false) do
    question =
      dngettext(
        "polls",
        "Delete this poll with %{count} answer? The poll and the answer go to the trash.",
        "Delete this poll with %{count} answers? The poll and the answers go to the trash.",
        answers
      )

    if Keila.Polls.remarks?(poll),
      do: question <> " " <> dgettext("polls", "Remarks are deleted at once."),
      else: question
  end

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

  # Options without shown numbers come last.
  defp agreement(option, totals) do
    case totals[to_string(option.id)] do
      nil -> {-1, -1}
      t -> {t.yes, t.yes + t.maybe}
    end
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

  @doc "Number of people on the list (with a contact) who have not answered yet."
  def unanswered_count(participants),
    do: Enum.count(participants, &(&1.contact && is_nil(&1.answered_at)))

  @doc "Number of people (with a contact) who were sent an invitation."
  def invited_count(participants),
    do: Enum.count(participants, &(&1.contact && &1.invited_at))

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

  def error_message(:answers_private),
    do:
      dgettext(
        "polls",
        "Answers cannot be shared with other participants after someone has answered."
      )

  def error_message(:options_changed),
    do: dgettext("polls", "The options have changed. Please open the form again.")

  def error_message(:maybe_not_offered),
    do: maybe_not_offered() <> " " <> choose_marked_dates()

  def error_message(:open_poll),
    do: dgettext("polls", "Anyone with the link can answer this poll. Nobody is invited to it.")

  def error_message(:has_participants),
    do: dgettext("polls", "Not possible because contacts are already on the list.")

  def error_message(:special_purpose), do: missing_text(:special_purpose)

  def error_message(:not_ready),
    do: dgettext("polls", "This poll cannot be opened yet. The page lists what is missing.")

  def error_message(:invalid_open_poll),
    do:
      dgettext(
        "polls",
        "The end must be in the future and at the last date at the latest. Please edit the poll."
      )

  def error_message(:answer_gone),
    do: dgettext("polls", "There is no such answer any more.")

  def error_message(:answers_deleted), do: dgettext("polls", "The answers have been deleted.")

  def error_message(:no_options), do: dgettext("polls", "Add at least one option first.")

  def error_message(:anonymous_limit),
    do:
      dgettext(
        "polls",
        "An anonymous poll cannot limit the places: “Full” would reveal what a person chose."
      )

  def error_message(:anonymous_option),
    do: dgettext("polls", "Once someone has answered an anonymous poll, no option can be added.")

  def error_message(:nothing_chosen), do: dgettext("polls", "Please choose an option.")

  def error_message(:too_many_choices),
    do: dgettext("polls", "You chose more options than allowed.")

  def error_message(:option_full),
    do: dgettext("polls", "This option is full. Please choose another one.")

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

  @doc "The events a helper list can belong to."
  def event_options(events) do
    [{dgettext("polls", "No event"), ""}] ++
      Enum.map(events, fn event ->
        date =
          Calendar.strftime(DateTime.shift_zone!(event.starts_at, event.time_zone), "%d.%m.%Y")

        {"#{event.title} (#{date})", to_string(event.id)}
      end)
  end
end
