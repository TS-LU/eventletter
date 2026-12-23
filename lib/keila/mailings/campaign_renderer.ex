defmodule Keila.Mailings.CampaignRenderer do
  @moduledoc """
  Module for rendering a `Keila.Mailings.Campaign` into a `Keila.Mailings.Renderer.Output`
  struct with `render/2` and `render_preview/2`. `to_input/3` maps a campaign into a
  `Keila.Mailings.Renderer.Input`. Counting links is a post-render step.
  """

  alias Keila.Mailings.Campaign
  alias Keila.Mailings.Message
  alias Keila.Mailings.Renderer
  alias Keila.Mailings.Renderer.{Input, Output}
  alias Keila.Contacts.Contact
  require Logger

  @doc """
  Renders a campaign message into `Output` and counts its links if the level allows it.
  """
  @spec render(Campaign.t(), Message.t()) :: Output.t()
  def render(%Campaign{} = campaign, %Message{} = message) do
    unsubscribe_link = Keila.Mailings.get_unsubscribe_link(campaign.project_id, message.id)

    campaign
    |> to_input(message.contact, %{"unsubscribe_link" => unsubscribe_link})
    |> Renderer.render()
    |> put_visual_text_unsubscribe(campaign, unsubscribe_link)
    |> maybe_put_tracking(campaign, message)
  end

  @default_preview_contact %Contact{
    id: "c_id",
    first_name: "Jane",
    last_name: "Doe",
    email: "jane.doe@example.com",
    data: %{}
  }

  @doc """
  Renders a campaign preview with a placeholder unsubscribe link and a sample
  contact (unless one is provided). With `nil`, it is rendered without a contact,
  as on the public page of a campaign.
  """
  @spec render_preview(Campaign.t(), Contact.t() | nil) :: Output.t()
  def render_preview(%Campaign{} = campaign, contact \\ @default_preview_contact) do
    campaign
    |> to_input(contact)
    |> Renderer.render_preview()
  end

  @doc "Maps a campaign and contact into an Input."
  @spec to_input(Campaign.t(), Contact.t() | nil, map()) :: Input.t()
  def to_input(%Campaign{} = campaign, contact, assigns \\ %{}) do
    assigns =
      assigns
      |> Map.put_new("campaign", Map.take(campaign, [:id, :data, :subject, :preview_text]))
      |> maybe_put_public_link(campaign)

    %Input{
      type: campaign.settings.type,
      subject: campaign.subject,
      mjml_body: render_mjml_body(campaign),
      html_body: campaign.html_body,
      text_body: campaign.text_body,
      json_body: campaign.json_body,
      mjml_content: campaign.mjml_content,
      html_content: campaign.html_content,
      text_content: campaign.text_content,
      template: campaign.template,
      contact: contact,
      recipient_email: contact && contact.email,
      assigns: assigns
    }
    # Eventletter: placeholders such as %Vorname%
    |> Keila.SimplePlaceholders.to_liquid()
  end

  defp put_visual_text_unsubscribe(
         %Output{valid?: true, text_body: text} = output,
         campaign,
         link
       )
       when is_binary(text) do
    if KeilaWeb.VisualEditor.visual?(campaign) and not String.contains?(text, link),
      do: %{output | text_body: text <> "\n" <> link},
      else: output
  end

  defp put_visual_text_unsubscribe(output, _campaign, _link), do: output

  # Eventletter: a visual campaign always has an unsubscribe link (ADR 0017)
  defp render_mjml_body(campaign) do
    if KeilaWeb.VisualEditor.visual?(campaign),
      do: KeilaWeb.VisualEditor.prepare_for_render(campaign.mjml_body),
      else: campaign.mjml_body
  end

  defp maybe_put_public_link(assigns, %{public_link_enabled: true, id: id} = campaign)
       when not is_nil(id) do
    link = Keila.Mailings.get_public_campaign_link(campaign)
    put_in(assigns, ["campaign", "public_link"], link)
  end

  defp maybe_put_public_link(assigns, _campaign), do: assigns

  defp maybe_put_tracking(%Output{valid?: false} = output, _campaign, _message), do: output

  defp maybe_put_tracking(%Output{html_body: nil} = output, _campaign, _message),
    do: output

  # Eventletter: only what the level of the message allows (privacy by default)
  defp maybe_put_tracking(%Output{} = output, campaign, message) do
    case Keila.Tracking.Level.for_message(campaign, message) do
      :off -> output
      :counted -> put_counting_links(output, campaign)
    end
  end

  # Eventletter: links that count without knowing who, and no pixel
  defp put_counting_links(%Output{} = output, campaign) do
    html =
      output.html_body
      |> Floki.parse_document!()
      |> Keila.Tracking.Counting.put_links(campaign)
      |> Keila.Templates.Html.to_document()

    %Output{output | html_body: html}
  rescue
    e ->
      Logger.warning(
        "CampaignRenderer: counting links failed for campaign #{campaign.id}, sending without them: #{Exception.message(e)}"
      )

      output
  end
end

defimpl Keila.Mailings.Renderable, for: Keila.Mailings.Campaign do
  defdelegate to_input(campaign, contact, assigns), to: Keila.Mailings.CampaignRenderer
end
