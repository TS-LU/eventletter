defmodule KeilaWeb.ArchiveFiles do
  @moduledoc """
  Files of a campaign on its public archive page (ADR 0005, amendment).

  Keila's `KeilaWeb.PublicCampaignController` calls this module at two marked
  places; everything else lives here, so updates of Keila touch as little as
  possible. The page always lists the files with name and size. Only with the
  campaign setting `archive_attachments` each entry is a download link
  (served by `KeilaWeb.ArchiveFileController`).
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Mailings.CampaignAttachments

  @doc "Adds `allow-downloads` to the sandbox CSP when files can be downloaded."
  @spec csp(String.t(), Keila.Mailings.Campaign.t()) :: String.t()
  def csp(csp, campaign) do
    if CampaignAttachments.archive_downloads?(campaign) and
         CampaignAttachments.list(campaign) != [],
       do: String.replace(csp, "sandbox", "sandbox allow-downloads", global: false),
       else: csp
  end

  @doc "Adds the list of files to the HTML of the archive page, before `</body>`."
  @spec add_to_html(String.t(), Keila.Mailings.Campaign.t()) :: String.t()
  def add_to_html(html, campaign) do
    case CampaignAttachments.list(campaign) do
      [] -> html
      files -> insert_before_body_end(html, html_block(files, campaign))
    end
  end

  @doc "Adds the list of files below the text of a text-only archive page."
  @spec add_to_text(String.t(), Keila.Mailings.Campaign.t()) :: String.t()
  def add_to_text(text, campaign) do
    case CampaignAttachments.list(campaign) do
      [] ->
        text

      files ->
        downloads? = CampaignAttachments.archive_downloads?(campaign)

        lines =
          Enum.map_join(files, "\n", fn file ->
            line = "- #{file.filename} (#{size(file)})"
            if downloads?, do: line <> "\n  " <> file_url(campaign, file), else: line
          end)

        text <>
          "\n\n---\n" <>
          dgettext("eventletter", "Files sent with this email") <> ":\n" <> lines <> "\n"
    end
  end

  defp html_block(files, campaign) do
    downloads? = CampaignAttachments.archive_downloads?(campaign)

    items =
      Enum.map_join(files, "", fn file ->
        name = escape(file.filename)

        label =
          if downloads?,
            do:
              ~s|<a href="#{escape(file_url(campaign, file))}" target="_blank" rel="noopener" style="color:inherit">#{name}</a>|,
            else: name

        ~s|<li>#{label} <span style="color:#6b7280">(#{size(file)})</span></li>|
      end)

    note =
      if downloads?,
        do: "",
        else:
          ~s|<p style="margin:8px 0 0;color:#6b7280">#{escape(dgettext("eventletter", "The files are only available to the recipients of the email."))}</p>|

    ~s|<div id="archive-attachments" style="max-width:600px;margin:24px auto;padding:16px;font-family:sans-serif;font-size:14px;border-top:1px solid #d1d5db">| <>
      ~s|<p style="margin:0 0 8px;font-weight:bold">#{escape(dgettext("eventletter", "Files sent with this email"))}</p>| <>
      ~s|<ul style="margin:0;padding-left:20px">#{items}</ul>| <> note <> "</div>"
  end

  defp insert_before_body_end(html, block) do
    case Regex.run(~r{</body>}i, html, return: :index) do
      [{index, _}] ->
        binary_part(html, 0, index) <> block <> binary_part(html, index, byte_size(html) - index)

      nil ->
        html <> block
    end
  end

  defp file_url(campaign, file) do
    KeilaWeb.Router.Helpers.archive_file_url(
      KeilaWeb.Endpoint,
      :show,
      Keila.PublicAddress.segment(campaign),
      file.id,
      CampaignAttachments.archive_token(file.id)
    )
  end

  defp size(file), do: KeilaWeb.CampaignView.format_file_size(file.byte_size)

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
