defmodule Keila.Layouts do
  @moduledoc """
  Layouts without HTML (ADR 0010, part 3).

  In the interface, Keila's email templates are called *layouts*. This module
  adds two things on top of them:

    * a header with an optional logo line for classic layouts. It is stored
      in the layout's assigns (`layout_header`, `layout_logo_url`) and put
      above the content of Markdown and block campaigns;
    * a form that creates a new layout from an existing one without writing
      HTML: name, header, logo, signature and the default texts of the
      content slots.

  The result is an ordinary Keila template, so campaigns and events use it
  as before.
  """

  use KeilaWeb.Gettext

  alias Keila.Templates
  alias Keila.Templates.{HybridTemplate, Slot, Template}
  import Keila.Mailings.Renderer.LiquidRenderer, only: [render_liquid_and_markdown: 2]

  @header_key "layout_header"
  @logo_key "layout_logo_url"

  @doc "Name of the assign that holds the header text (Markdown)."
  def header_key, do: @header_key

  @doc "Name of the assign that holds the logo address."
  def logo_key, do: @logo_key

  # Rendering

  @doc """
  Puts the layout header above the content of a Markdown campaign.

  Expects the assigns after the main content was rendered (`body_blocks` and
  `main_text`). Without header or logo, the assigns are returned unchanged.
  """
  @spec put_header(map()) :: {:ok, map()} | {:error, String.t()}
  def put_header(assigns) do
    case render_header(assigns) do
      {:ok, nil} ->
        {:ok, assigns}

      {:ok, {text, html}} ->
        main_text = assigns["main_text"] || ""
        main_text = if text == "", do: main_text, else: text <> "\n\n" <> main_text

        {:ok,
         assigns
         |> Map.put("body_blocks", [header_block(html) | assigns["body_blocks"] || []])
         |> Map.put("main_text", main_text)}

      {:error, reason} ->
        {:error, "Error processing layout header: " <> reason}
    end
  end

  @doc """
  Puts the layout header in front of the blocks of a block campaign. A header
  that cannot be rendered is left out; the campaign is still sent.
  """
  @spec prepend_header([map()], map()) :: [map()]
  def prepend_header(blocks, assigns) do
    case render_header(assigns) do
      {:ok, {_text, html}} -> [header_block(html) | blocks]
      _other -> blocks
    end
  end

  defp header_block(html), do: %{"type" => "markdown", "data" => html}

  defp render_header(assigns) do
    header = blank_to_nil(assigns[@header_key])
    logo = blank_to_nil(assigns[@logo_key])

    cond do
      is_nil(header) and is_nil(logo) ->
        {:ok, nil}

      is_nil(header) ->
        {:ok, {"", logo_html(logo)}}

      true ->
        with {:ok, text, html} <- render_liquid_and_markdown(header, assigns) do
          {:ok, {String.trim(text), logo_html(logo) <> html}}
        end
    end
  end

  defp logo_html(nil), do: ""

  defp logo_html(url) do
    if valid_logo_url?(url) do
      src = url |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

      ~s(<p class="layout-logo" style="text-align: center;">) <>
        ~s(<img src="#{src}" alt="" style="max-width: 240px; height: auto;"></p>)
    else
      ""
    end
  end

  @doc "A logo address must be an `https` or `http` link."
  @spec valid_logo_url?(String.t() | nil) :: boolean()
  def valid_logo_url?(url) when is_binary(url) do
    case URI.parse(String.trim(url)) do
      %URI{scheme: scheme, host: host} when scheme in ["https", "http"] and is_binary(host) ->
        host != ""

      _other ->
        false
    end
  end

  def valid_logo_url?(_url), do: false

  # Creating a layout from another one

  @doc """
  The layouts a new layout can start from: Keila's classic default layout
  first, then the project's own layouts.
  """
  @spec base_options(Keila.Projects.Project.id()) :: [{String.t(), String.t()}]
  def base_options(project_id) do
    own =
      project_id
      |> Templates.get_project_templates()
      |> Enum.map(&{&1.name, &1.id})

    [{dgettext("eventletter", "Classic layout (default)"), "default"} | own]
  end

  @doc """
  Returns the layout a new one starts from: `"default"` (or nothing) gives
  Keila's classic layout, an id one of the project's layouts.
  """
  @spec base(Keila.Projects.Project.id(), String.t() | nil) :: Template.t() | nil
  def base(_project_id, base) when base in [nil, "", "default"] do
    %Template{
      name: dgettext("eventletter", "Classic layout (default)"),
      type: :hybrid,
      assigns: %{"signature" => HybridTemplate.signature()}
    }
  end

  def base(project_id, id) do
    Templates.get_project_template(project_id, id)
  rescue
    Ecto.Query.CastError -> nil
  end

  @doc """
  The form values a new layout starts with when it is based on `template`.
  """
  @spec form_values(Template.t()) :: map()
  def form_values(%Template{} = template) do
    assigns = template.assigns || %{}

    %{
      "name" => "",
      "header" => assigns[@header_key] || "",
      "logo_url" => assigns[@logo_key] || "",
      "signature" => assigns["signature"] || HybridTemplate.signature(),
      "slots" => Map.new(slots(template), &{&1.name, &1.default_content})
    }
  end

  @doc """
  Whether the layout has a header and signature that this form can change.
  Only classic layouts do; HTML, MJML and text layouts have them in their
  own code, so the form only changes their content slots.
  """
  @spec classic?(Template.t()) :: boolean()
  def classic?(%Template{type: type}), do: type in [:hybrid, "hybrid"]

  @doc "The content slots of a layout, in the order of its code."
  @spec slots(Template.t()) :: [Slot.t()]
  def slots(%Template{} = template) do
    case slot_body(template) do
      {_field, body, mode} -> Templates.get_content_slots(body, mode: mode)
      nil -> []
    end
  end

  defp slot_body(%Template{type: type} = template) do
    case type do
      t when t in [:mjml, "mjml"] -> {:mjml_body, template.mjml_body, :mjml}
      t when t in [:html, "html"] -> {:html_body, template.html_body, :html}
      t when t in [:text, "text"] -> {:text_body, template.text_body, :text}
      _other -> nil
    end
  end

  @doc """
  Builds the new layout (not saved) from `base` and the form values `params`.
  Used for the preview and for saving.
  """
  @spec build(Template.t(), map()) :: Template.t()
  def build(%Template{} = base, params) do
    template = %Template{
      name: String.trim(params["name"] || ""),
      type: base.type,
      styles: base.styles,
      assigns: base.assigns || %{},
      mjml_body: base.mjml_body,
      html_body: base.html_body,
      text_body: base.text_body,
      project_id: base.project_id
    }

    if classic?(base) do
      assigns =
        template.assigns
        |> put_or_delete(@header_key, params["header"])
        |> put_or_delete(@logo_key, params["logo_url"])
        |> Map.put("signature", params["signature"] || "")

      %{template | assigns: assigns}
    else
      put_slot_defaults(template, params["slots"] || %{})
    end
  end

  defp put_or_delete(assigns, key, value) do
    case blank_to_nil(value) do
      nil -> Map.delete(assigns, key)
      value -> Map.put(assigns, key, String.trim(value))
    end
  end

  @doc """
  Replaces the default texts of the named content slots. Slots that are not
  named in `defaults` keep their text; the slot tags themselves stay.
  """
  @spec put_slot_defaults(Template.t(), map()) :: Template.t()
  def put_slot_defaults(%Template{} = template, defaults) do
    case slot_body(template) do
      {field, body, _mode} when is_binary(body) ->
        Map.put(template, field, replace_slot_defaults(body, defaults))

      _other ->
        template
    end
  end

  @slot_regex ~r{(<keila-content\s+name\s*=\s*["']?([^"'\s>/]+)["']?[^>]*?)(?:\s*/>|>.*?</keila-content>)}s

  @doc false
  def replace_slot_defaults(body, defaults) do
    Regex.replace(@slot_regex, body, fn full, open, name ->
      case Map.fetch(defaults, name) do
        {:ok, text} when is_binary(text) ->
          open <> ">\n" <> String.trim(text) <> "\n</keila-content>"

        _other ->
          full
      end
    end)
  end

  @doc """
  Saves the new layout in the project. Returns the changeset with errors
  when the name is missing or the logo address is not a link.
  """
  @spec create(Keila.Projects.Project.id(), Template.t(), map()) ::
          {:ok, Template.t()} | {:error, Ecto.Changeset.t()}
  def create(project_id, %Template{} = base, params) do
    template = build(base, params)
    logo = blank_to_nil(params["logo_url"])

    if (classic?(base) and logo) && not valid_logo_url?(logo) do
      changeset =
        %Template{}
        |> Ecto.Changeset.change()
        |> Ecto.Changeset.add_error(
          :logo_url,
          dgettext("eventletter", "The logo must be a link starting with https://.")
        )

      {:error, %{changeset | action: :insert}}
    else
      Templates.create_template(project_id, %{
        "name" => template.name,
        "type" => to_string(template.type),
        "styles" => template.styles,
        "assigns" => template.assigns,
        "mjml_body" => template.mjml_body,
        "html_body" => template.html_body,
        "text_body" => template.text_body
      })
    end
  end

  defp blank_to_nil(value) when is_binary(value) do
    if String.trim(value) == "", do: nil, else: value
  end

  defp blank_to_nil(_value), do: nil
end
