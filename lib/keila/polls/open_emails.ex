defmodule Keila.Polls.OpenEmails do
  @moduledoc """
  Subject and body of the emails to people who answered an open date poll. They
  use the layout of event emails without a template and load nothing from
  outside. Nothing that the visitor typed is in them: the address may belong to
  somebody else.
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Events.Emails, as: EventEmails
  alias Keila.Polls.{Emails, OpenAnswerLink, OpenResponse, Poll}
  alias Keila.{Privacy, ProjectSettings}

  @doc """
  The email of `kind` for an answer: `:link` with the placeholder of the
  personal link, or `:date` with the chosen date. The poll needs its options.
  """
  @spec build(:link | :date, Poll.t(), OpenResponse.t(), pos_integer()) ::
          %EventEmails.Content{}
  def build(kind, %Poll{} = poll, %OpenResponse{} = response, address_hours) do
    controller = Privacy.controller_line(ProjectSettings.get_or_new(poll.project_id))

    poll
    |> Emails.with_locale(fn ->
      {subject, parts} = content(kind, poll, response, address_hours)

      closing =
        {:paragraphs, dgettext("polls", "Responsible: %{controller}.", controller: controller)}

      parts = [{:paragraphs, dgettext("polls", "Hello,")}] ++ parts ++ [closing]
      EventEmails.render(subject, parts)
    end)
    |> EventEmails.with_closing(poll.project_id, nil)
  end

  defp content(:link, poll, response, address_hours) do
    {dgettext("polls", "Your answer: %{title}", title: poll.title),
     [
       {:paragraphs,
        dgettext(
          "polls",
          "somebody, probably you, answered the date poll “%{title}” and entered this address.",
          title: poll.title
        )},
       if(response.wants_date,
         do:
           {:paragraphs,
            dgettext(
              "polls",
              "Please open the page and confirm that the answer is yours. Only then do we send you the date once it is fixed."
            )}
       ),
       {:button, dgettext("polls", "Open answer"), OpenAnswerLink.placeholder(),
        dgettext(
          "polls",
          "This link is personal. Anyone who has it can open, change and delete the answer."
        )},
       {:paragraphs,
        dgettext(
          "polls",
          "Was it not you? Then choose “This was not me” on the page, and the answer is deleted. You can also ignore this message."
        )},
       {:paragraphs,
        dngettext(
          "polls",
          "Without a confirmation we delete this address after %{count} hour.",
          "Without a confirmation we delete this address after %{count} hours.",
          address_hours
        )}
     ]}
  end

  defp content(:date, poll, _response, _address_hours) do
    option = Enum.find(poll.options, &(&1.id == poll.chosen_option_id))

    # The link to the meeting is not given to everybody with the public link.
    online =
      if poll.online_meeting_url,
        do: [
          dgettext(
            "polls",
            "The meeting takes place online. You get the link from the organisers."
          )
        ],
        else: []

    {dgettext("polls", "Date fixed: %{title}", title: poll.title),
     [
       {:paragraphs, dgettext("polls", "Thank you for your answers. The date has been fixed:")},
       {:box, poll.title,
        Emails.fixed_details(%{poll | online_meeting_url: nil}, option) ++ online},
       {:paragraphs,
        dgettext(
          "polls",
          "The calendar file attached to this email adds the date to your calendar."
        )},
       {:paragraphs,
        dgettext(
          "polls",
          "You get this email because you asked for it when you answered. We now delete your address. If the date changes later, we cannot tell you."
        )}
     ]}
  end
end
