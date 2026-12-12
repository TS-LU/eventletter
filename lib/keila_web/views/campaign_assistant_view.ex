defmodule KeilaWeb.CampaignAssistantView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  import KeilaWeb.AssistantView, only: [progress: 1]

  @doc "The steps for the progress bar. Without a draft only the first is open."
  def steps(conn, campaign) do
    for {key, label} <- [
          {"start", dgettext("eventletter", "Start")},
          {"recipients", dgettext("eventletter", "Recipients")},
          {"content", dgettext("eventletter", "Content")},
          {"review", dgettext("eventletter", "Check")}
        ] do
      path =
        campaign &&
          Routes.campaign_assistant_path(conn, :show, campaign.project_id, campaign.id, key)

      {key, label, path}
    end
  end

  @doc "The editor of the draft, with a link back to the assistant."
  def editor_path(conn, campaign),
    do: Routes.campaign_path(conn, :edit, campaign.project_id, campaign.id, assistant: 1)

  @doc "Choices of a segment."
  def segment_options(segments),
    do: [{gettext("All Contacts"), ""}] ++ Enum.map(segments, &{&1.name, &1.id})

  @doc "Choices of a sender."
  def sender_options(senders),
    do: Enum.map(senders, &{"#{&1.name} (#{&1.from_name} <#{&1.from_email}>)", &1.id})
end
