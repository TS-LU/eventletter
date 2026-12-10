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
  alias Keila.Polls.{Participant, Poll}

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
        {:paragraphs, intro(kind)},
        if(kind == :invitation and poll.description, do: {:description, poll.description}),
        {:box, poll.title, details(poll)},
        {:button, dgettext("polls", "Choose dates"), Polls.answer_url(participant),
         dgettext("polls", "This link is personal. Anyone who has it can answer on your behalf.")}
      ]

      EventEmails.render(subject(kind, poll), parts, colors)
    end)
  end

  defp fixed_details(poll, option) do
    [
      option &&
        EventEmails.format_span(option.starts_at, option.ends_at, option.all_day, poll.time_zone),
      if(poll.location, do: dgettext("polls", "Where: %{location}", location: poll.location))
    ]
    |> Enum.reject(&is_nil/1)
  end

  @doc "Runs `fun` with the Gettext locale of the poll."
  def with_locale(%Poll{language: lang}, fun) do
    locale = if lang in EventEmails.languages(), do: lang, else: "en"
    Gettext.with_locale(KeilaWeb.Gettext.Backend, locale, fun)
  end

  defp subject(:invitation, poll), do: dgettext("polls", "Date poll: %{title}", title: poll.title)

  defp subject(:reminder, poll),
    do: dgettext("polls", "Reminder: date poll %{title}", title: poll.title)

  defp greeting(%Participant{contact: %{first_name: name}}) when is_binary(name) and name != "",
    do: dgettext("polls", "Hello %{name},", name: name)

  defp greeting(_participant), do: dgettext("polls", "Hello,")

  defp intro(:invitation),
    do:
      dgettext(
        "polls",
        "We are looking for a date. Please tell us which of these dates suit you."
      )

  defp intro(:reminder),
    do:
      dgettext(
        "polls",
        "You have not answered the date poll yet. Please tell us which of these dates suit you."
      )

  defp details(poll) do
    dates =
      Enum.map(poll.options, fn option ->
        EventEmails.format_span(option.starts_at, option.ends_at, option.all_day, poll.time_zone)
      end)

    [
      if(poll.location, do: dgettext("polls", "Where: %{location}", location: poll.location)),
      dates,
      if(poll.closes_at,
        do:
          dgettext("polls", "Please answer by %{date}.",
            date: EventEmails.format_datetime(poll.closes_at, poll.time_zone)
          )
      )
    ]
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
  end
end
