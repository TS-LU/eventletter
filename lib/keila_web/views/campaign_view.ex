defmodule KeilaWeb.CampaignView do
  use KeilaWeb, :view
  require Keila
  import Ecto.Changeset, only: [get_field: 2]

  @doc "Formats a size in bytes as KB or MB."
  def format_file_size(bytes) when bytes < 1_000_000, do: "#{max(div(bytes, 1000), 1)} KB"

  def format_file_size(bytes),
    do: "#{:erlang.float_to_binary(bytes / 1_000_000, decimals: 1)} MB"

  @doc "Message for an error when adding or removing a campaign file."
  def attachment_error(:not_a_pdf), do: gettext("Only PDF files can be attached.")

  def attachment_error(:too_large),
    do: gettext("The files of a campaign may not be larger than 10 MB together.")

  def attachment_error(:too_many_files), do: gettext("A campaign can have at most 5 files.")

  def attachment_error(:campaign_sent),
    do: gettext("Files cannot be changed once sending has started.")

  def attachment_error(_reason), do: gettext("The file could not be saved.")

  @doc "Message for a LiveView upload error."
  def upload_error(:too_large), do: attachment_error(:too_large)
  def upload_error(:not_accepted), do: attachment_error(:not_a_pdf)
  def upload_error(_error), do: attachment_error(:other)

  def plain_text_preview(text) do
    """
    <!doctype html>
    <html>
      <head><meta charset="utf-8"/></head>
      <body style="margin: 0; padding: 20px; background: #eee; font-family: mono;;">
        <div style="max-width: 80ch; margin: 0 auto; padding: 20px;background: white; white-space: pre-line">
    #{Plug.HTML.html_escape(text || "")}
        </div>
      </body>
    </html>
    """
  end

  @doc """
  A readable message for a failed preview delivery. Technical details of the
  error are not shown.
  """
  @spec preview_error(term()) :: String.t()
  def preview_error(reason) do
    cond do
      smtp_error?(reason, :auth_failed) ->
        gettext(
          "Login to the mail server failed. Check the user name and password of the sender."
        )

      reason == :invalid_email ->
        gettext("One of the email addresses is not valid.")

      reason == :timeout ->
        gettext("The mail server did not answer in time. Please try again later.")

      true ->
        gettext("The mail server did not accept the email. Check the settings of the sender.")
    end
  end

  # gen_smtp errors, for example {:no_more_hosts, {:permanent_failure, host, :auth_failed}}
  # or {:retries_exceeded, {:temporary_failure, host, :auth_failed}}.
  defp smtp_error?({_kind, {_failure, _host, reason}}, reason), do: true
  defp smtp_error?({_failure, _host, reason}, reason), do: true
  defp smtp_error?(_other, _reason), do: false
end
