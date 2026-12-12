defmodule KeilaWeb.VisualEditor do
  @moduledoc """
  Visual MJML editor for campaigns (ADR 0017).

  A campaign made with the visual editor is an MJML campaign with
  `data["editor"] == "visual"`. Only such campaigns open in the visual
  editor; MJML written by hand opens in the code editor, so that the visual
  editor does not reformat it. Administrators of the instance can switch a
  visual campaign to the code view.
  """

  use KeilaWeb.Gettext
  alias Keila.Mailings.Campaign

  @type mode :: :visual_and_code | nil

  @doc "Whether `campaign` was made with the visual editor."
  @spec visual?(Campaign.t() | map()) :: boolean()
  def visual?(%{data: %{"editor" => "visual"}, settings: %{type: :mjml}}), do: true
  def visual?(_campaign), do: false

  @doc """
  How the editor of `campaign` opens: `:visual_and_code` (canvas with a switch
  to the MJML code) for campaigns made with the visual editor, `nil` for the
  others.
  """
  @spec mode(Campaign.t() | map()) :: mode()
  def mode(campaign), do: if(visual?(campaign), do: :visual_and_code)

  @doc """
  Params of the form for a new campaign: the choice "visual" becomes an MJML
  campaign marked as visual, with a first section to start from.
  """
  @spec put_new_campaign_params(map(), Keila.Projects.Project.id() | nil) :: map()
  def put_new_campaign_params(params, project_id \\ nil)

  def put_new_campaign_params(
        %{"settings" => %{"type" => "visual"} = settings} = params,
        project_id
      ) do
    params
    |> Map.put("settings", Map.put(settings, "type", "mjml"))
    |> Map.update("data", %{"editor" => "visual"}, &put_editor/1)
    |> Map.put("template_id", nil)
    |> Map.put("mjml_body", starter_body(club(project_id)))
  end

  def put_new_campaign_params(params, _project_id), do: params

  # The form sends the data of the campaign as JSON text. Text that is not a
  # JSON object stays as it is, so that the form shows the error.
  defp put_editor(data) when is_map(data), do: Map.put(data, "editor", "visual")
  defp put_editor(data) when data in [nil, ""], do: %{"editor" => "visual"}

  defp put_editor(data) when is_binary(data) do
    case Jason.decode(data) do
      {:ok, map} when is_map(map) -> Map.put(map, "editor", "visual")
      _ -> data
    end
  end

  defp put_editor(data), do: data

  @font_stack "Helvetica, Arial, sans-serif"
  @footer_class "eventletter-footer"

  @doc "CSS class of the locked footer section of a visual campaign."
  @spec footer_class() :: String.t()
  def footer_class, do: @footer_class

  @doc """
  Colours, fonts and logo of the theme of a project (ADR 0004), as the club
  blocks of the editor use them. Without a project the instance theme counts.
  Fonts are written for an attribute (single quotes); the logo is an absolute
  address, because emails are read outside the site.
  """
  @spec club(Keila.Projects.Project.id() | nil) :: map()
  def club(project_id \\ nil) do
    theme = Keila.Themes.get_theme(project_id)
    settings = if project_id, do: Keila.ProjectSettings.get_or_new(project_id)

    %{
      language: settings && settings.language,
      signature: settings && settings.signature,
      footer_text: settings && settings.footer_text,
      name: theme.name,
      logo: absolute(theme.logo_url),
      accent: theme.accent_color,
      accent_dark: theme.accent_dark_color,
      accent_text: theme.accent_text_color,
      heading_font: attribute_font(theme.heading_font),
      body_font: attribute_font(theme.body_font)
    }
  end

  @doc "The club settings as JSON text for the editor."
  @spec club_json(Keila.Projects.Project.id() | nil) :: String.t()
  def club_json(project_id), do: project_id |> club() |> Jason.encode!()

  defp absolute(nil), do: nil
  defp absolute("/" <> _ = path), do: KeilaWeb.Endpoint.url() <> path
  defp absolute(url), do: url

  defp attribute_font(key), do: key |> Keila.Themes.font_stack() |> String.replace("\"", "'")

  @doc "MJML of a new visual campaign, in the language of the interface."
  @spec starter_body(map() | nil) :: String.t()
  def starter_body(club \\ nil) do
    with_language(club, fn -> do_starter_body(club) end)
  end

  # The texts of a project can be in another language than the interface
  defp with_language(%{language: language}, fun) when language in ~w(de en fr lb),
    do: Gettext.with_locale(KeilaWeb.Gettext.Backend, language, fun)

  defp with_language(_club, fun), do: fun.()

  defp do_starter_body(club) do
    greeting = escape(dgettext("editor", "Hello"))
    text = escape(dgettext("editor", "Write your text here."))

    """
    <mjml>
      #{head(club)}
      <mj-body>
        #{logo_section(club)}<mj-section>
          <mj-column>
            <mj-text #{heading_attributes(club)}>#{greeting} {{ contact.first_name }}</mj-text>
            <mj-text>#{text}</mj-text>#{signature(club)}
          </mj-column>
        </mj-section>
        #{footer(club)}
      </mj-body>
    </mjml>
    """
  end

  @doc """
  The MJML a visual campaign is rendered from. Every visual campaign has an
  unsubscribe link and a font that needs no download: a footer is added when
  the body has no `unsubscribe_link`, and a default font is set when the body
  sets none. Both are no-ops for a body made by the visual editor.
  """
  @spec prepare_for_render(String.t() | nil) :: String.t() | nil
  def prepare_for_render(mjml) when is_binary(mjml) do
    mjml |> ensure_font() |> ensure_footer()
  end

  def prepare_for_render(mjml), do: mjml

  defp ensure_footer(mjml) do
    if String.contains?(mjml, "unsubscribe_link") do
      mjml
    else
      String.replace(mjml, "</mj-body>", footer() <> "\n</mj-body>", global: false)
    end
  end

  defp ensure_font(mjml) do
    cond do
      Regex.match?(~r/<mj-all\b/, mjml) ->
        mjml

      Regex.match?(~r/<mj-attributes\s*>/, mjml) ->
        String.replace(mjml, ~r/<mj-attributes\s*>/, "<mj-attributes>" <> all_font(),
          global: false
        )

      Regex.match?(~r/<mj-head\s*>/, mjml) ->
        String.replace(mjml, ~r/<mj-head\s*>/, "<mj-head>" <> attributes(), global: false)

      Regex.match?(~r/<mjml\s*>/, mjml) ->
        String.replace(mjml, ~r/<mjml\s*>/, "<mjml>" <> head(), global: false)

      true ->
        mjml
    end
  end

  defp head(club), do: "<mj-head>" <> attributes(club) <> "</mj-head>"
  defp head, do: head(nil)

  defp attributes(nil), do: "<mj-attributes>" <> all_font() <> "</mj-attributes>"

  defp attributes(club) do
    "<mj-attributes>" <>
      ~s(<mj-all font-family="#{escape(club.body_font)}" />) <>
      ~s(<mj-button background-color="#{club.accent}" color="#{club.accent_text}" />) <>
      "</mj-attributes>"
  end

  defp attributes, do: attributes(nil)
  defp all_font, do: ~s(<mj-all font-family="#{@font_stack}" />)

  defp heading_attributes(nil), do: ~s(font-size="24px" font-weight="bold")

  defp heading_attributes(club),
    do:
      ~s(font-size="24px" font-weight="bold" font-family="#{escape(club.heading_font)}" color="#{club.accent_dark}")

  defp logo_section(%{logo: logo} = club) when is_binary(logo) do
    alt = escape(club.name)

    ~s(<mj-section>\n      <mj-column>\n        <mj-image src="#{escape(logo)}" alt="#{alt}" width="120px" align="left" />\n      </mj-column>\n    </mj-section>\n    )
  end

  defp logo_section(_club), do: ""

  defp signature(%{signature: signature}) when is_binary(signature) and signature != "" do
    html = signature |> escape() |> String.replace(~r/\r?\n/, "<br/>")
    "\n            <mj-text>#{html}</mj-text>"
  end

  defp signature(_club), do: ""

  defp footer(club \\ nil)

  defp footer(%{footer_text: text}) when is_binary(text) and text != "" do
    footer_html(escape(text))
  end

  defp footer(_club),
    do: footer_html(escape(dgettext("editor", "You receive this email because you subscribed.")))

  defp footer_html(note) do
    link = escape(dgettext("editor", "Unsubscribe"))

    """
    <mj-section css-class="#{@footer_class}">
          <mj-column>
            <mj-text font-size="12px" color="#6b7280" align="center">#{note} <a href="{{ unsubscribe_link }}">#{link}</a></mj-text>
          </mj-column>
        </mj-section>\
    """
  end

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
