defmodule KeilaWeb.CampaignAssistantController do
  @moduledoc """
  A new email in four steps (ADR 0022): start, recipients, content, check.

  The first step creates the draft, every further step saves it. Writing,
  testing and sending stay in the editor. Emails that are sent or scheduled
  are not changed here.
  """
  use KeilaWeb, :controller

  import Ecto.Changeset, only: [change: 1]

  alias Keila.{Contacts, Mailings, ProjectSettings, Templates}
  alias Keila.Mailings.Campaign

  @steps ~w(start recipients content review)
  @kinds ~w(visual markdown)

  @external_resource "priv/email_templates/default-markdown-content.md"
  @default_markdown_body File.read!("priv/email_templates/default-markdown-content.md")

  plug :authorize when action not in [:new, :create]

  @doc "The steps in their order."
  @spec steps() :: [String.t()]
  def steps, do: @steps

  def new(conn, _params),
    do: render_start(conn, change(%Campaign{}), "visual")

  def create(conn, params) do
    project = current_project(conn)
    params = params["campaign"] || %{}
    kind = if params["kind"] in @kinds, do: params["kind"], else: "visual"

    case Mailings.create_campaign(project.id, new_params(project.id, kind, params)) do
      {:ok, campaign} ->
        conn
        |> KeilaWeb.DossierPicker.save(:campaign, campaign)
        |> redirect(to: step_path(conn, campaign, "recipients"))

      {:error, changeset} ->
        conn |> put_status(400) |> render_start(changeset, kind)
    end
  end

  def show(conn, %{"step" => step}) when step in @steps,
    do: render_step(conn, step, change(conn.assigns.campaign))

  def show(conn, _params),
    do: redirect(conn, to: step_path(conn, conn.assigns.campaign, "start"))

  def update(conn, %{"step" => "start", "campaign" => params}),
    do: save(conn, "start", Map.take(params, ["subject"]), "recipients")

  def update(conn, %{"step" => "recipients", "campaign" => params}),
    do: save(conn, "recipients", Map.take(params, ["segment_id", "sender_id"]), "content")

  def update(conn, _params), do: show(conn, %{})

  defp save(conn, step, params, next) do
    campaign = conn.assigns.campaign

    case Mailings.update_campaign(campaign.id, params) do
      {:ok, campaign} ->
        conn
        |> KeilaWeb.DossierPicker.save(:campaign, campaign)
        |> redirect(to: step_path(conn, campaign, next))

      {:error, changeset} ->
        conn |> put_status(400) |> render_step(step, changeset)
    end
  end

  defp current_project(conn), do: conn.assigns.current_project

  # Sender, recipients and the public link are taken over from the previous
  # email, or from the settings of the project for the first one (ADR 0019).
  defp new_params(project_id, kind, params) do
    previous =
      Mailings.get_latest_project_campaign(project_id) ||
        ProjectSettings.campaign_defaults(project_id)

    inherited =
      previous
      |> Map.take([:sender_id, :segment_id, :public_link_enabled])
      |> Map.new(fn {key, value} -> {Atom.to_string(key), value} end)

    Map.merge(inherited, content_params(project_id, kind, params))
  end

  defp content_params(project_id, "visual", params) do
    %{"subject" => params["subject"], "settings" => %{"type" => "visual"}}
    |> KeilaWeb.VisualEditor.put_new_campaign_params(project_id)
  end

  defp content_params(_project_id, "markdown", params) do
    %{
      "subject" => params["subject"],
      "template_id" => params["template_id"],
      "settings" => %{"type" => "markdown"},
      "text_body" => @default_markdown_body
    }
  end

  defp render_start(conn, changeset, kind) do
    project = current_project(conn)

    layouts =
      project.id
      |> Templates.get_project_templates()
      |> Enum.filter(&(&1.type == :hybrid))

    default_layout = ProjectSettings.campaign_defaults(project.id)[:template_id]

    conn
    |> put_meta(:title, dgettext("eventletter", "New email"))
    |> assign(:campaign, nil)
    |> assign(:changeset, changeset)
    |> assign(:kind, kind)
    |> assign(:layouts, layouts)
    |> assign(:default_layout, Map.get(changeset.params || %{}, "template_id", default_layout))
    |> render("start.html")
  end

  defp render_step(conn, step, changeset) do
    project = current_project(conn)
    campaign = conn.assigns.campaign
    segments = Contacts.get_project_segments(project.id)
    senders = Mailings.get_project_senders(project.id)
    segment = Enum.find(segments, &(&1.id == campaign.segment_id))

    conn
    |> put_meta(:title, dgettext("eventletter", "New email"))
    |> assign(:changeset, changeset)
    |> assign(:segments, segments)
    |> assign(:senders, senders)
    |> assign(:segment, segment)
    |> assign(:sender, Enum.find(senders, &(&1.id == campaign.sender_id)))
    |> assign(:recipient_count, recipient_count(project.id, segment))
    |> assign(:step, step)
    |> render("#{step}.html")
  end

  defp recipient_count(project_id, segment) do
    # Eventletter: the same contacts as the delivery (ADR 0031)
    segment_filter = Keila.Events.Registrations.audience_filter(segment)
    filter = %{"$and" => [segment_filter, %{"status" => "active"}]}
    Contacts.get_project_contacts_count(project_id, filter: filter)
  end

  defp step_path(conn, campaign, step),
    do: Routes.campaign_assistant_path(conn, :show, campaign.project_id, campaign.id, step)

  defp authorize(conn, _opts) do
    project_id = current_project(conn).id

    case Mailings.get_project_campaign(project_id, conn.path_params["id"]) do
      nil ->
        raise KeilaWeb.NotFoundError

      %{sent_at: nil, scheduled_for: nil} = campaign ->
        assign(conn, :campaign, campaign)

      campaign ->
        conn
        |> redirect(to: Routes.campaign_path(conn, :edit, project_id, campaign.id))
        |> halt()
    end
  end
end
