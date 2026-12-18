defmodule Keila.Tracking.PublicLinks do
  @moduledoc """
  Tells apart the link targets written in an email from those that were filled
  in per recipient. Summaries without a list of people name only the former, as
  a personalised target may carry data about one person.
  """

  import Ecto.Query

  alias Keila.Mailings.Campaign
  alias Keila.Repo
  alias Keila.Templates.Template
  alias Keila.Tracking.Link

  @type source :: String.t() | {:layout_text, String.t()}

  @fields [
    :text_body,
    :html_body,
    :mjml_body,
    :json_body,
    :text_content,
    :html_content,
    :mjml_content
  ]

  @doc """
  The tracked link targets of the campaigns that appear literally in the
  content or layout of one of them. A caller that asks repeatedly passes the
  result of `sources/1` it has loaded once.
  """
  @spec static([Campaign.id()], [source()] | nil) :: [String.t()]
  def static(campaign_ids, sources \\ nil) do
    urls =
      from(l in Link, where: l.campaign_id in ^campaign_ids, select: l.url, distinct: true)
      |> Repo.all()

    sources = sources || if urls == [], do: [], else: sources(campaign_ids)

    Enum.filter(urls, &written?(&1, sources))
  end

  @doc "The contents and layouts of the campaigns as text."
  @spec sources([Campaign.id()]) :: [source()]
  def sources(campaign_ids) do
    campaigns = from(c in Campaign, where: c.id in ^campaign_ids) |> Repo.all()
    template_ids = campaigns |> Enum.map(& &1.template_id) |> Enum.reject(&is_nil/1)
    templates = from(t in Template, where: t.id in ^template_ids) |> Repo.all()

    bodies =
      for record <- campaigns ++ templates,
          field <- @fields,
          value = Map.get(record, field),
          value not in [nil, ""] do
        if is_binary(value), do: value, else: Jason.encode!(value)
      end

    layout_texts =
      for %Template{type: :hybrid, assigns: assigns} <- templates,
          key <- ["signature", Keila.Layouts.header_key()],
          is_map(assigns),
          value = Map.get(assigns, key),
          is_binary(value),
          do: {:layout_text, value}

    bodies ++ layout_texts
  end

  # HTML sources may write the ampersand of a query string as an entity.
  defp written?(url, sources) do
    escaped = String.replace(url, "&", "&amp;")

    Enum.any?(sources, fn
      {:layout_text, text} ->
        Enum.any?([url, escaped], fn target ->
          Regex.match?(~r/(?:^|[\s(<"'])#{Regex.escape(target)}(?=$|[\s)>"'])/u, text)
        end)

      text ->
        String.contains?(text, url) or String.contains?(text, escaped)
    end)
  end
end
