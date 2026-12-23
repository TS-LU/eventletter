defmodule Keila.Polls.Emails do
  @moduledoc """
  Subject and body of date poll emails (ADR 0007, step 3): the invitation and
  the reminder, and since ADR 0011 the email that announces the chosen date. They share the layout of event emails
  (`Keila.Events.Emails.render/3`), so they look the same and fit the same
  templates. Texts use the `polls` Gettext domain in the poll's language
  (English, German, French or Luxembourgish).
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Events.Emails, as: EventEmails
  alias Keila.Polls
  alias Keila.Polls.{OptionText, Participant, Poll}

  @doc """
  Builds the email of `kind` (`:invitation`, `:reminder`, `:manual_reminder`
  `:date_fixed` or `:date_changed`) for one participant.
  """
  @spec build(atom(), Poll.t(), Participant.t(), map()) :: %EventEmails.Content{}
  def build(kind, poll, participant, colors \\ %{})

  def build(:manual_reminder, poll, participant, colors),
    do: build(:reminder, poll, participant, colors)

  def build(kind, %Poll{} = poll, %Participant{} = participant, colors)
      when kind in [:date_fixed, :date_changed] do
    with_locale(poll, fn ->
      option = Enum.find(poll.options, &(&1.id == poll.chosen_option_id))

      {subject, intro, calendar} =
        if kind == :date_changed do
          {dgettext("polls", "New date: %{title}", title: poll.title),
           dgettext("polls", "Please note that the date has changed. The new date is:"),
           dgettext(
             "polls",
             "The calendar file attached to this email moves the date in your calendar."
           )}
        else
          {dgettext("polls", "Date fixed: %{title}", title: poll.title),
           dgettext("polls", "Thank you for your answers. The date has been fixed:"),
           dgettext(
             "polls",
             "The calendar file attached to this email adds the date to your calendar."
           )}
        end

      parts = [
        {:paragraphs, greeting(participant)},
        {:paragraphs, intro},
        {:box, poll.title, fixed_details(poll, option)},
        {:paragraphs, calendar}
      ]

      EventEmails.render(subject, parts, colors)
    end)
  end

  def build(kind, %Poll{} = poll, %Participant{} = participant, colors)
      when kind in [:invitation, :reminder] do
    with_locale(poll, fn ->
      parts = [
        {:paragraphs, greeting(participant)},
        {:paragraphs, intro(kind, poll.kind)},
        if(kind == :invitation and poll.description, do: {:description, poll.description}),
        {:box, poll.title, details(poll)},
        {:button, button(poll.kind), Polls.answer_url(participant),
         dgettext("polls", "This link is personal. Anyone who has it can answer on your behalf.")}
      ]

      EventEmails.render(subject(kind, poll), parts, colors)
    end)
  end

  @doc "The reminder to a helper on the day before the shifts."
  @spec shift_reminder(Poll.t(), Participant.t(), [Keila.Polls.Option.t()], map()) ::
          %EventEmails.Content{}
  def shift_reminder(%Poll{} = poll, %Participant{} = participant, shifts, colors \\ %{}) do
    with_locale(poll, fn ->
      location =
        if poll.location, do: [dgettext("polls", "Where: %{location}", location: poll.location)]

      parts = [
        {:paragraphs, greeting(participant)},
        {:paragraphs,
         dgettext("polls", "Thank you for helping. This is what you signed up for tomorrow:")},
        {:box, poll.title,
         Enum.map(shifts, &OptionText.text(&1, poll)) ++
           Enum.reject([time_zone_note(poll, shifts)], &is_nil/1) ++
           (location || []) ++ online_meeting(poll)},
        {:paragraphs,
         dgettext("polls", "If you cannot come, please tell the organisers in good time.")},
        {:button, dgettext("polls", "See your sign-up"), Polls.answer_url(participant),
         dgettext("polls", "This link is personal. Anyone who has it can answer on your behalf.")}
      ]

      EventEmails.render(
        dgettext("polls", "Tomorrow: %{title}", title: poll.title),
        parts,
        colors
      )
    end)
  end

  @doc "The lines about the chosen date, for the box of an email."
  @spec fixed_details(Poll.t(), Keila.Polls.Option.t() | nil) :: list()
  def fixed_details(poll, option) do
    [
      option &&
        EventEmails.format_span(option.starts_at, option.ends_at, option.all_day, poll.time_zone),
      option && time_zone_note(poll, [option]),
      if(poll.location, do: dgettext("polls", "Where: %{location}", location: poll.location)),
      online_meeting(poll)
    ]
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
  end

  # A line of the box of `Keila.Events.Emails.render/3` with the link.
  defp online_meeting(%Poll{online_meeting_url: nil}), do: []
  defp online_meeting(%Poll{online_meeting_url: url}), do: [{:online_meeting, url}]

  @doc """
  The line that names the time zone of the poll, for the times of the given
  options and the closing time. `nil` when no time of day is shown.
  """
  @spec time_zone_note(Poll.t(), [Keila.Polls.Option.t()], DateTime.t() | nil) :: String.t() | nil
  def time_zone_note(%Poll{} = poll, options, closes_at \\ nil) do
    times =
      for option <- options,
          not option.all_day,
          datetime <- [option.starts_at, option.ends_at],
          do: datetime

    EventEmails.time_zone_note([closes_at | times], poll.time_zone)
  end

  @doc "Runs `fun` with the Gettext locale of the poll."
  def with_locale(%Poll{language: lang}, fun) do
    locale = if lang in EventEmails.languages(), do: lang, else: "en"
    Gettext.with_locale(KeilaWeb.Gettext.Backend, locale, fun)
  end

  defp subject(:invitation, %{kind: :date} = poll),
    do: dgettext("polls", "Date poll: %{title}", title: poll.title)

  defp subject(:invitation, %{kind: :vote} = poll),
    do: dgettext("polls", "Vote: %{title}", title: poll.title)

  defp subject(:invitation, %{kind: :choice} = poll),
    do: dgettext("polls", "Poll: %{title}", title: poll.title)

  defp subject(:invitation, %{kind: :helpers} = poll),
    do: dgettext("polls", "Helpers wanted: %{title}", title: poll.title)

  defp subject(:reminder, %{kind: :date} = poll),
    do: dgettext("polls", "Reminder: date poll %{title}", title: poll.title)

  defp subject(:reminder, poll), do: dgettext("polls", "Reminder: %{title}", title: poll.title)

  defp button(:date), do: dgettext("polls", "Choose dates")
  defp button(:vote), do: dgettext("polls", "Cast your vote")
  defp button(:choice), do: dgettext("polls", "Choose")
  defp button(:helpers), do: dgettext("polls", "Sign up")

  defp greeting(%Participant{contact: %{first_name: name}}) when is_binary(name) and name != "",
    do: dgettext("polls", "Hello %{name},", name: name)

  defp greeting(_participant), do: dgettext("polls", "Hello,")

  defp intro(:invitation, :vote),
    do: dgettext("polls", "We would like to know your opinion. Please cast your vote.")

  defp intro(:invitation, :choice),
    do: dgettext("polls", "Please tell us what you choose.")

  defp intro(:invitation, :helpers),
    do: dgettext("polls", "We are looking for helpers. Please sign up where you can help.")

  defp intro(:reminder, kind) when kind != :date,
    do: dgettext("polls", "You have not answered yet. Please take a moment to do so.")

  defp intro(:invitation, :date),
    do:
      dgettext(
        "polls",
        "We are looking for a date. Please tell us which of these dates suit you."
      )

  defp intro(:reminder, :date),
    do:
      dgettext(
        "polls",
        "You have not answered the date poll yet. Please tell us which of these dates suit you."
      )

  defp details(poll) do
    dates = Enum.map(poll.options, &OptionText.text(&1, poll))

    [
      if(poll.location, do: dgettext("polls", "Where: %{location}", location: poll.location)),
      online_meeting(poll),
      dates,
      if(poll.closes_at,
        do:
          dgettext("polls", "Please answer by %{date}.",
            date: EventEmails.format_datetime(poll.closes_at, poll.time_zone)
          )
      ),
      time_zone_note(poll, poll.options, poll.closes_at)
    ]
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
  end
end
