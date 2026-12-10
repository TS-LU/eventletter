defmodule KeilaWeb.PublicPollView do
  use KeilaWeb, :view

  alias Keila.Events.Emails

  def format_option(option, poll),
    do: Emails.format_span(option.starts_at, option.ends_at, option.all_day, poll.time_zone)

  def answer_label(:yes), do: dgettext("polls", "Yes")
  def answer_label(:maybe), do: dgettext("polls", "If need be")
  def answer_label(:no), do: dgettext("polls", "No")
  def answer_label(nil), do: dgettext("polls", "Not answered")

  def answer_values, do: [:yes, :maybe, :no]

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

  def error_message(:poll_closed), do: dgettext("polls", "This poll no longer accepts answers.")

  def error_message(:removed),
    do: dgettext("polls", "This invitation has been withdrawn.")

  def error_message(_), do: dgettext("polls", "Your answers could not be saved.")
end
