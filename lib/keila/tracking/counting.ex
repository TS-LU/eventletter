defmodule Keila.Tracking.Counting do
  @moduledoc """
  Counting links (Eventletter): the link in an email is the same for every
  recipient and only raises a number per link and day. There is no pixel.

  Links to this instance, such as unsubscribe and reply links, are never
  changed. Neither is a link that is not written like this in the campaign or
  its layout, because it may be made for one person.
  """

  use Keila.Repo
  alias Keila.Mailings.Campaign
  alias Keila.Tracking.{Link, LinkCount}
  alias KeilaWeb.Router.Helpers, as: Routes

  # What may follow an address where it is written: the end, a quote, a space,
  # a bracket or a backslash.
  @after_address "(?=$|[\"'\\s<>)\\]\\\\])"

  @doc "Replaces the links of a parsed HTML email with counting links."
  @spec put_links(Floki.html_tree(), Campaign.t()) :: Floki.html_tree()
  def put_links(tree, %Campaign{} = campaign) do
    source = source(campaign)

    Floki.find_and_update(tree, "a[href^=\"https://\"], a[href^=\"http://\"]", fn
      {tag, attributes} ->
        {_, href} = List.keyfind(attributes, "href", 0)

        if countable?(href, source),
          do: {tag, List.keyreplace(attributes, "href", 0, {"href", url(href, campaign.id)})},
          else: {tag, attributes}
    end)
  end

  @doc "Counts one click and returns the address of the link."
  @spec count(String.t(), String.t()) :: {:ok, String.t()} | :error
  def count(link_id, hmac, opts \\ []) do
    with true <- Plug.Crypto.secure_compare(hmac(link_id), hmac),
         %Link{} = link <- Repo.get(Link, link_id) do
      if Keyword.get(opts, :count?, true) and counting_enabled?(link.campaign_id) do
        Repo.insert_all(
          LinkCount,
          [%{link_id: link.id, campaign_id: link.campaign_id, day: Date.utc_today(), count: 1}],
          on_conflict: [inc: [count: 1]],
          conflict_target: [:link_id, :day]
        )
      end

      {:ok, link.url}
    else
      _ -> :error
    end
  end

  defp counting_enabled?(campaign_id) do
    from(c in Campaign,
      join: s in Keila.ProjectSettings.Settings,
      on: s.project_id == c.project_id,
      where: c.id == ^campaign_id and s.tracking_level == "counted"
    )
    |> Repo.exists?()
  end

  defp url(href, campaign_id) do
    %Link{id: id} = Keila.Tracking.get_or_register_link(href, campaign_id)
    Routes.tracking_url(KeilaWeb.Endpoint, :count_click, id, hmac(id))
  end

  defp hmac(link_id) do
    key = Application.get_env(:keila, KeilaWeb.Endpoint) |> Keyword.fetch!(:secret_key_base)

    :crypto.mac(:hmac, :sha256, key, "counted-link:" <> link_id)
    |> Base.url_encode64(padding: false)
  end

  defp countable?(href, source) do
    not String.starts_with?(href, KeilaWeb.Endpoint.url()) and written?(href, source)
  end

  # The whole address, not the start of a longer one.
  defp written?(href, source) do
    Regex.match?(Regex.compile!(Regex.escape(href) <> @after_address), source)
  end

  defp source(campaign) do
    campaign = Repo.preload(campaign, :template)
    template = campaign.template

    [
      campaign.text_body,
      campaign.html_body,
      campaign.mjml_body,
      encode(campaign.json_body),
      encode(campaign.text_content),
      encode(campaign.html_content),
      encode(campaign.mjml_content),
      encode(campaign.data),
      template && template.text_body,
      template && template.html_body,
      template && template.mjml_body,
      template && encode(template.assigns)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n")
    |> String.replace("&amp;", "&")
  end

  defp encode(nil), do: nil
  defp encode(value), do: Jason.encode!(value)
end
