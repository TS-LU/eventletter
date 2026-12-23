defmodule KeilaWeb.CampaignEventBlocks.Content do
  @moduledoc """
  The text of an event for a newsletter; `KeilaWeb.CampaignBlocks.Content`
  writes it for each kind of editor.

  The link to the online meeting, the entry code and numbers of participants
  are never part of it.
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Events.{Emails, Event, CampaignBlocks}
  alias Keila.Mailings.BlockText
  alias KeilaWeb.CampaignBlocks.Content

  @doc "Languages a block can be written in."
  defdelegate languages, to: Content

  @doc """
  The block for a campaign of `type`. `language` is one of `languages/0`;
  anything else means the language of the event. See
  `KeilaWeb.CampaignBlocks.Content.render/3` for the result.
  """
  @spec build(Event.t(), CampaignBlocks.button(), atom(), String.t() | nil) :: map()
  def build(%Event{} = event, button, type, language \\ nil) do
    language = if language in languages(), do: language, else: Emails.locale(event)

    Gettext.with_locale(KeilaWeb.Gettext.Backend, language, fn ->
      event |> facts(button) |> Content.render(type, event.project_id)
    end)
  end

  defp facts(event, button) do
    place = Content.clean(event.location)
    meeting_point = meeting_point(Content.clean(event.meeting_point))

    %{
      title: Content.clean(event.title),
      strong: Emails.format_when(event),
      details: Enum.reject([place, meeting_point], &is_nil/1),
      zone: if(not event.all_day, do: zone(event)),
      text: nil,
      button: button(button)
    }
  end

  defp zone(event), do: Emails.time_zone_note([event.starts_at, event.ends_at], event.time_zone)

  defp meeting_point(nil), do: nil
  defp meeting_point(text), do: dgettext("events", "Meeting point:") <> " " <> text

  defp button({:register, url}),
    do: {dgettext("events", "Register"), BlockText.clean_url(url)}

  defp button({:link, url}),
    do: {dgettext("events", "More information"), BlockText.clean_url(url)}

  defp button({:none, _why}), do: nil
end
