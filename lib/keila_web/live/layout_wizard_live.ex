defmodule KeilaWeb.LayoutWizardLive do
  @moduledoc """
  Creates a new layout from an existing one without writing HTML
  (ADR 0010, part 3), with a preview that follows every change.
  """
  use KeilaWeb, :live_view

  alias Keila.Layouts
  alias Keila.Mailings.Renderer
  alias Keila.Templates.Template

  @external_resource "priv/email_templates/default-markdown-content.md"
  @default_markdown_body File.read!("priv/email_templates/default-markdown-content.md")

  @impl true
  def mount(_params, session, socket) do
    Gettext.put_locale(session["locale"])
    project = session["current_project"]
    base_id = session["base"] || "default"
    base = Layouts.base(project.id, base_id) || Layouts.base(project.id, "default")
    base_id = if base.id, do: base.id, else: "default"

    socket =
      socket
      |> assign(:current_project, project)
      |> assign(:base_options, Layouts.base_options(project.id))
      |> put_base(base_id, base, "")

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    Phoenix.View.render(KeilaWeb.LayoutWizardView, "new_live.html", assigns)
  end

  @impl true
  def handle_event("change", %{"layout" => params}, socket) do
    project = socket.assigns.current_project
    base_id = params["base"] || socket.assigns.base_id

    if base_id != socket.assigns.base_id do
      base = Layouts.base(project.id, base_id) || Layouts.base(project.id, "default")
      {:noreply, put_base(socket, base_id, base, params["name"] || "")}
    else
      {:noreply, socket |> assign(:values, merge_values(socket, params)) |> put_preview()}
    end
  end

  def handle_event("save", %{"layout" => params}, socket) do
    project = socket.assigns.current_project
    values = merge_values(socket, params)

    case Layouts.create(project.id, socket.assigns.base, values) do
      {:ok, template} ->
        {:noreply,
         socket
         |> put_flash(:info, dgettext("eventletter", "Layout created."))
         |> redirect(to: Routes.template_path(socket, :edit, project.id, template.id))}

      {:error, changeset} ->
        {:noreply, socket |> assign(:values, values) |> assign(:errors, errors(changeset))}
    end
  end

  defp put_base(socket, base_id, base, name) do
    values = base |> Layouts.form_values() |> Map.put("name", name)

    socket
    |> assign(:base_id, base_id)
    |> assign(:base, base)
    |> assign(:classic?, Layouts.classic?(base))
    |> assign(:slots, Layouts.slots(base))
    |> assign(:values, values)
    |> assign(:errors, %{})
    |> put_preview()
  end

  defp merge_values(socket, params) do
    slots = Map.merge(socket.assigns.values["slots"] || %{}, params["slots"] || %{})

    socket.assigns.values
    |> Map.merge(Map.take(params, ["name", "header", "logo_url", "signature"]))
    |> Map.put("slots", slots)
  end

  defp errors(changeset) do
    Map.new(changeset.errors, fn {field, {message, opts}} ->
      {field, KeilaWeb.ErrorHelpers.translate_error({message, opts})}
    end)
  end

  defp put_preview(socket) do
    template = Layouts.build(socket.assigns.base, socket.assigns.values)
    assign(socket, :preview, render_preview(template))
  end

  defp render_preview(%Template{type: :hybrid} = template) do
    preview(%Renderer.Input{
      type: :markdown,
      subject: "",
      text_body: @default_markdown_body,
      template: template,
      assigns: %{"campaign" => %{"subject" => template.name}}
    })
  end

  defp render_preview(%Template{type: type} = template) do
    preview(%Renderer.Input{
      type: type,
      subject: "",
      text_body: template.text_body,
      template: template,
      assigns: %{"campaign" => %{"subject" => template.name}}
    })
  end

  defp preview(input) do
    output = Renderer.render_preview(input)
    output.html_body || KeilaWeb.CampaignView.plain_text_preview(output.text_body)
  end
end
