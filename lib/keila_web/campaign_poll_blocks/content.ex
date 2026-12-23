defmodule KeilaWeb.CampaignPollBlocks.Content do
  @moduledoc """
  The text of a poll for a newsletter; `KeilaWeb.CampaignBlocks.Content` writes
  it for each kind of editor.

  It says what is asked, what there is to choose from and until when. Numbers,
  names, results, the link to the online meeting and personal answer links are
  never part of it (see `Keila.Polls.CampaignBlocks`).
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Events.Emails, as: EventEmails
  alias Keila.Mailings.BlockText
  alias Keila.Polls.{CampaignBlocks, Emails, OptionText, Poll}
  alias KeilaWeb.CampaignBlocks.Content

  @doc """
  The block for a campaign of `type`. `target` says where people answer (see
  `Keila.Polls.CampaignBlocks.target/1`), `language` is one of
  `KeilaWeb.CampaignBlocks.Content.languages/0`; anything else means the
  language of the poll. The options of the poll must be loaded.
  """
  @spec build(Poll.t(), CampaignBlocks.target(), atom(), String.t() | nil) :: map()
  def build(%Poll{} = poll, target, type, language \\ nil) do
    render = fn -> poll |> facts(target) |> Content.render(type, poll.project_id) end

    if language in Content.languages(),
      do: Gettext.with_locale(KeilaWeb.Gettext.Backend, language, render),
      else: Emails.with_locale(poll, render)
  end

  defp facts(poll, target) do
    %{
      title: Content.clean(poll.title),
      strong: closing(poll),
      details: Enum.reject([Content.clean(poll.location) | options(poll)], &is_nil/1),
      zone: Emails.time_zone_note(poll, poll.options, poll.closes_at),
      text: how_to_answer(target),
      button: button(target)
    }
  end

  defp closing(%Poll{closes_at: nil}), do: nil

  defp closing(poll) do
    dgettext("polls", "Answers until %{date}",
      date: EventEmails.format_datetime(poll.closes_at, poll.time_zone)
    )
  end

  # The answers of a vote are always yes, no and abstain
  defp options(%Poll{kind: :vote}), do: []

  defp options(poll),
    do: [heading(poll.kind) | Enum.map(poll.options, &option(&1, poll))]

  defp option(option, poll), do: "• " <> Content.clean(OptionText.text(option, poll))

  defp heading(:date), do: dgettext("polls", "Proposed dates:")
  defp heading(:choice), do: dgettext("polls", "To choose from:")
  defp heading(:helpers), do: dgettext("polls", "Tasks and shifts:")

  defp how_to_answer(:invited),
    do:
      dgettext(
        "polls",
        "Invited people answer through the personal link in their invitation email."
      )

  defp how_to_answer({:open, _url}), do: nil

  defp button(:invited), do: nil
  defp button({:open, url}), do: {dgettext("polls", "Answer"), BlockText.clean_url(url)}
end
