defmodule KeilaWeb.CampaignAudience do
  @moduledoc """
  Line in the campaign list that shows who a campaign goes to: segment name
  and number of recipients. Only visible to organisers, never in emails or
  the archive.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Mailings.CampaignAudience

  attr :campaign, :map, required: true

  def line(assigns) do
    assigns = assign(assigns, :audience, CampaignAudience.get(assigns.campaign))

    ~H"""
    <p class="text-sm text-gray-300 mb-1" data-campaign-audience>
      {@audience.segment_name || dgettext("eventletter", "All contacts")} · {if @campaign.sent_at,
        do: dngettext("eventletter", "%{count} recipient", "%{count} recipients", @audience.count),
        else:
          dngettext(
            "eventletter",
            "currently %{count} recipient",
            "currently %{count} recipients",
            @audience.count
          )}
    </p>
    """
  end
end
