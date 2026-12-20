defmodule Keila.SystemMail do
  @moduledoc """
  Layout of the system emails of an instance: confirm account, confirm email
  address, reset password, sign-in link and confirm sender address.

  An email has a plain text part and an HTML part with the same content:
  the name of the instance, a heading, a short text, one button, the link
  to copy as a fallback, a note for anybody who did not ask for the email and
  a small footer. The HTML part uses nested tables and inline styles so that
  it holds up in Outlook, Apple Mail, Gmail and on phones. Only the dark
  appearance and the narrow screen use a `<style>` block; clients that
  ignore it still show a readable email.

  The emails belong to the instance, not to a project, so they use the
  instance theme (`Keila.Themes.get_theme/0`): its name and its colours. Colours
  that do not reach a contrast of 4.5:1 are replaced by the neutral
  EventLetter colours. The name is shown as text; no logo image is loaded,
  so nothing is fetched when the email is opened and nothing depends on the
  email program showing images. There is no tracking pixel and no redirected
  link.

  All texts and the link are HTML-escaped. Texts come from Gettext in the
  `eventletter` domain and are translated in the locale of the job.
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend

  import Swoosh.Email, only: [html_body: 2, text_body: 2]

  alias Keila.Themes
  alias Keila.Themes.Color

  @default_colors %{
    accent: "#10b981",
    button: "#047857",
    button_text: "#ffffff"
  }

  @white {255, 255, 255}
  @dark_card {17, 24, 39}
  @min_contrast 4.5
  # Links in the dark appearance get more than the minimum, so they stand out from the text
  @dark_link_contrast 7.0

  @typedoc """
  Content of an email.

  - `:heading`, `:paragraphs`: the heading and the texts above the button
  - `:action`: `{label, url}` of the button; without it there is no button
  - `:note`: the note for anybody who did not ask for the email
  - `:preheader`: the preview text of the email list (HTML only)
  - `:one_time`: the link works only once (default `true`)
  """
  @type content :: %{
          required(:heading) => String.t(),
          required(:paragraphs) => [String.t()],
          optional(:action) => {String.t(), String.t()},
          optional(:note) => String.t(),
          optional(:preheader) => String.t(),
          optional(:one_time) => boolean()
        }

  @doc """
  Sets the HTML body and the text body of `email`.
  """
  @spec put_bodies(Swoosh.Email.t(), content()) :: Swoosh.Email.t()
  def put_bodies(email, content) do
    theme = Themes.get_theme()

    email
    |> html_body(html(content, theme))
    |> text_body(text(content, theme))
  end

  @doc "Name of the instance as it appears in the emails."
  @spec name() :: String.t()
  def name, do: Themes.get_theme().name

  # ---------------------------------------------------------------------------
  # Plain text
  # ---------------------------------------------------------------------------

  @doc "The plain text part, with the same content as the HTML part."
  @spec text(content(), Themes.Theme.t()) :: String.t()
  def text(content, theme) do
    action =
      case content[:action] do
        {label, url} -> label <> ":\n" <> url
        nil -> nil
      end

    [
      theme.name,
      content.heading,
      Enum.join(content.paragraphs, "\n\n"),
      action,
      content[:note],
      "-- \n" <> footer(content, theme)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n\n")
    |> Kernel.<>("\n")
  end

  defp footer(content, theme) do
    if Map.get(content, :one_time, true),
      do:
        dgettext("eventletter", "Sent by %{name}. This link can be used once.", name: theme.name),
      else: dgettext("eventletter", "Sent by %{name}.", name: theme.name)
  end

  # ---------------------------------------------------------------------------
  # HTML
  # ---------------------------------------------------------------------------

  @doc "The HTML part."
  @spec html(content(), Themes.Theme.t()) :: String.t()
  def html(content, theme) do
    colors = colors(theme)
    dark_link = dark_link_color(colors.button)
    name = escape(theme.name)
    heading = escape(content.heading)
    action = content[:action] |> usable_action()

    """
    <!DOCTYPE html>
    <html lang="#{escape(lang())}" xmlns="http://www.w3.org/1999/xhtml">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light dark">
    <meta name="supported-color-schemes" content="light dark">
    <title>#{heading}</title>
    <style>
    @media (prefers-color-scheme: dark) {
      .outer { background-color:#030712 !important; }
      .card { background-color:#111827 !important; }
      .primary { color:#f9fafb !important; }
      .secondary { color:#d1d5db !important; }
      .fallback { color:#{dark_link} !important; }
      .footer { border-top-color:#4b5563 !important; }
    }
    @media screen and (max-width:480px) {
      .outer-pad { padding:16px 8px !important; }
      .content-pad { padding:24px 20px !important; }
      .heading { font-size:24px !important; line-height:30px !important; }
    }
    </style>
    </head>
    <body class="outer" style="margin:0;padding:0;width:100%;background-color:#f3f4f6;color:#111827;font-family:Arial,Helvetica,sans-serif;-webkit-text-size-adjust:100%;-ms-text-size-adjust:100%;">
    #{preheader(content[:preheader])}<table role="presentation" class="outer" width="100%" border="0" cellspacing="0" cellpadding="0" bgcolor="#f3f4f6" style="width:100%;border-collapse:collapse;background-color:#f3f4f6;mso-table-lspace:0pt;mso-table-rspace:0pt;">
    <tr>
    <td class="outer-pad" align="center" style="padding:32px 16px;">
    <!--[if mso]><table role="presentation" width="600" border="0" cellspacing="0" cellpadding="0"><tr><td><![endif]-->
    <table role="presentation" class="card" width="100%" border="0" cellspacing="0" cellpadding="0" bgcolor="#ffffff" style="width:100%;max-width:600px;table-layout:fixed;border-collapse:collapse;background-color:#ffffff;mso-table-lspace:0pt;mso-table-rspace:0pt;">
    <tr><td height="6" bgcolor="#{colors.accent}" style="height:6px;line-height:6px;font-size:0;background-color:#{colors.accent};">&nbsp;</td></tr>
    <tr>
    <td class="content-pad" style="padding:32px;font-family:Arial,Helvetica,sans-serif;">
    <p class="primary" style="margin:0 0 32px;color:#111827;font-size:24px;line-height:30px;font-weight:bold;overflow-wrap:anywhere;word-wrap:break-word;">#{name}</p>
    <h1 class="primary heading" style="margin:0 0 16px;color:#111827;font-size:26px;line-height:32px;font-weight:bold;">#{heading}</h1>
    <div class="primary" style="margin:0 0 24px;color:#111827;font-size:16px;line-height:24px;">
    #{paragraphs(content.paragraphs)}
    </div>
    #{action_html(action, colors)}#{note(content[:note])}#{footer_html(footer(content, theme))}</td>
    </tr>
    </table>
    <!--[if mso]></td></tr></table><![endif]-->
    </td>
    </tr>
    </table>
    </body>
    </html>
    """
  end

  defp usable_action({label, url} = action) when is_binary(label) and is_binary(url) do
    if String.starts_with?(url, ["https://", "http://"]), do: action
  end

  defp usable_action(_action), do: nil

  defp paragraphs(texts) do
    Enum.map_join(texts, "\n", fn text ->
      ~s(<p style="margin:0 0 16px;">#{escape(text)}</p>)
    end)
  end

  # The preview text of the email list. The padding keeps the first words of the
  # body out of the preview.
  defp preheader(nil), do: ""

  defp preheader(text) do
    padding = String.duplicate("&zwnj;&nbsp;", 40)

    ~s(<div aria-hidden="true" style="display:none!important;visibility:hidden;opacity:0;color:#f3f4f6;height:0;width:0;max-height:0;max-width:0;overflow:hidden;mso-hide:all;font-size:1px;line-height:1px;">#{escape(text)}#{padding}</div>\n)
  end

  defp action_html(nil, _colors), do: ""

  defp action_html({label, url}, colors) do
    """
    <table role="presentation" border="0" cellspacing="0" cellpadding="0" style="margin:0 0 24px;border-collapse:collapse;mso-table-lspace:0pt;mso-table-rspace:0pt;">
    <tr>
    <td align="center" bgcolor="#{colors.button}" style="background-color:#{colors.button};mso-padding-alt:0;text-align:center;">
    <a href="#{escape(url)}" style="display:inline-block;background-color:#{colors.button};border-left:20px solid #{colors.button};border-right:20px solid #{colors.button};color:#{colors.button_text};font-family:Arial,Helvetica,sans-serif;font-size:16px;font-weight:bold;line-height:48px;text-align:center;text-decoration:none;white-space:nowrap;mso-line-height-rule:exactly;">#{escape(label)}</a>
    </td>
    </tr>
    </table>
    <p class="secondary" style="margin:0 0 8px;color:#4b5563;font-size:14px;line-height:21px;">#{escape(dgettext("eventletter", "If the button doesn’t work, copy this link into your browser:"))}</p>
    <p style="margin:0 0 24px;font-size:14px;line-height:21px;word-break:break-all;overflow-wrap:anywhere;word-wrap:break-word;">
    <a class="fallback" href="#{escape(url)}" style="color:#{colors.button};text-decoration:underline;word-break:break-all;overflow-wrap:anywhere;word-wrap:break-word;">#{escape(url)}</a>
    </p>
    """
  end

  defp note(nil), do: ""

  defp note(text) do
    ~s(<p class="secondary" style="margin:0 0 24px;color:#4b5563;font-size:14px;line-height:21px;">#{escape(text)}</p>\n)
  end

  defp footer_html(text) do
    ~s(<p class="secondary footer" style="margin:0;padding:16px 0 0;border-top:1px solid #d1d5db;color:#4b5563;font-size:12px;line-height:18px;">#{escape(text)}</p>\n)
  end

  defp lang do
    Gettext.get_locale(KeilaWeb.Gettext.Backend) |> String.replace("_", "-")
  end

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  # ---------------------------------------------------------------------------
  # Colours
  # ---------------------------------------------------------------------------

  @doc """
  Colours of the email: the thin line at the top (accent colour), the button and
  the text on it. The button and its text need a contrast of 4.5:1, and the
  button colour is also the link colour on white. Otherwise the neutral colours
  are used.
  """
  @spec colors(Themes.Theme.t()) :: %{
          accent: String.t(),
          button: String.t(),
          button_text: String.t()
        }
  def colors(theme) do
    accent = if Color.valid?(theme.accent_color), do: theme.accent_color, else: "#10b981"

    if readable?(theme.accent_dark_color, theme.accent_text_color) and
         readable?(theme.accent_dark_color, "#ffffff") do
      %{accent: accent, button: theme.accent_dark_color, button_text: theme.accent_text_color}
    else
      %{@default_colors | accent: accent}
    end
  end

  defp readable?(first, second) do
    with {:ok, a} <- Color.parse(first),
         {:ok, b} <- Color.parse(second) do
      Color.contrast(a, b) >= @min_contrast
    else
      _ -> false
    end
  end

  # The link colour in the dark appearance: the button colour made lighter until
  # it reads on the dark card.
  defp dark_link_color(button) do
    {:ok, rgb} = Color.parse(button)

    Enum.find_value(0..10, "#ffffff", fn step ->
      mixed = Color.mix(rgb, @white, step / 10)
      if Color.contrast(mixed, @dark_card) >= @dark_link_contrast, do: Color.to_hex(mixed)
    end)
  end
end
