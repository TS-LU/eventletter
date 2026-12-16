defmodule KeilaWeb.EventletterPermissions do
  @moduledoc """
  What each role may do in a project (ADR 0028). This is the one place that
  decides it for the pages: the router runs this plug for every route inside a
  project.

  A controller action that is not listed here needs `:manage`, so a route that
  a new version of Keila adds is closed to the other roles until somebody
  decides otherwise.

  Some things need `:manage` although the action is listed: changing something
  that is already on its way, such as an event with sent invitations or a
  template that a scheduled email uses.
  """
  import Plug.Conn
  import Ecto.Query
  alias Keila.Roles

  @view [
    {KeilaWeb.ProjectController, :show},
    {KeilaWeb.CampaignController, [:index, :stats, :view]},
    {KeilaWeb.CampaignAttachmentController, :show},
    {KeilaWeb.EventController, :index},
    {KeilaWeb.PollController, :index},
    {KeilaWeb.EventSeriesController, :show},
    {KeilaWeb.CampaignGroupController, [:index, :show]},
    {KeilaWeb.CampaignStatsController, :project},
    {KeilaWeb.ArchiveController, [:campaign, :event, :poll, :dossier]},
    {KeilaWeb.TableExportController, [:campaign, :event, :poll, :dossier, :statistics]}
  ]

  @participants [
    {KeilaWeb.EventController,
     [:show, :attendance, :attendance_print, :set_attendance, :export, :attachment]},
    {KeilaWeb.EventMessageController, :show},
    {KeilaWeb.PollController, [:show, :roster, :export]}
  ]

  @contacts [
    {KeilaWeb.ContactController, [:index, :index_unsubscribed, :index_unreachable, :edit]},
    {KeilaWeb.SegmentController, :index}
  ]

  @edit [
    {KeilaWeb.CampaignController, [:new, :post_new, :edit, :clone, :post_clone]},
    {KeilaWeb.CampaignAssistantController, [:new, :create, :show, :update]},
    {KeilaWeb.EventAssistantController, [:new, :create, :show, :update]},
    {KeilaWeb.TemplateController,
     [:index, :new, :post_new, :edit, :post_edit, :clone, :post_clone]},
    {KeilaWeb.ContentTemplateController,
     [
       :index,
       :new,
       :create,
       :drafts,
       :convert_drafts,
       :edit,
       :file,
       :duplicate,
       :create_campaign
     ]},
    {KeilaWeb.EventTemplateController,
     [
       :index,
       :new,
       :create,
       :edit,
       :update,
       :duplicate,
       :create_event,
       :add_file,
       :file,
       :from_event
     ]},
    {KeilaWeb.EventTypeController, :index},
    {KeilaWeb.LayoutWizardController, :new},
    {KeilaWeb.EventController,
     [
       :new,
       :create,
       :edit,
       :update,
       :duplicate,
       :add_attachment,
       :delete_attachment,
       :invite,
       :preview_invite,
       :add_participants,
       :remove_participant,
       # Entering the reply of another person is for those who edit, not for helpers
       :reply
     ]},
    {KeilaWeb.EventMessageController, [:new, :create, :edit, :update, :test]},
    {KeilaWeb.EventEmailController, [:show, :test]},
    {KeilaWeb.EventSendController, :new},
    {KeilaWeb.PollController,
     [
       :new,
       :create,
       :edit,
       :update,
       :copy,
       :invite,
       :add_participants,
       :remove_participant,
       :preview,
       :test_email,
       # Entering the answers of another person is for those who edit, not for helpers
       :edit_answers,
       :save_answers
     ]},
    {KeilaWeb.CampaignGroupController,
     [:create, :update, :set_campaigns, :set_events, :set_polls]}
  ]

  @permissions (for {permission, routes} <- [
                      view: @view,
                      participants: @participants,
                      contacts: @contacts,
                      edit: @edit
                    ],
                    {controller, actions} <- routes,
                    action <- List.wrap(actions),
                    into: %{} do
                  {{controller, action}, permission}
                end)

  # Changing these is only for drafts, unless the role includes `:manage`.
  @event_changes [
    :update,
    :add_attachment,
    :delete_attachment,
    :add_participants,
    :remove_participant
  ]
  @poll_changes [:update, :add_participants, :remove_participant]

  @doc "The permission that a controller action needs."
  @spec required(module(), atom()) :: Roles.permission()
  def required(controller, action), do: Map.get(@permissions, {controller, action}, :manage)

  @doc "Whether the role of the request includes a permission."
  @spec may?(Plug.Conn.t(), Roles.permission()) :: boolean()
  def may?(conn, permission),
    do: Roles.allows?(conn.assigns[:project_role] || :responsible, permission)

  @doc """
  Whether the role of the request opens a page. Used to leave out links and
  buttons that would only lead to the page "Not allowed".
  """
  @spec open?(Plug.Conn.t(), String.t(), String.t()) :: boolean()
  def open?(conn, method \\ "GET", path) do
    segments = path |> URI.parse() |> Map.fetch!(:path) |> String.split("/", trim: true)

    case Phoenix.Router.route_info(KeilaWeb.Router, method, segments, conn.host) do
      %{plug: controller, plug_opts: action, path_params: %{"project_id" => _}} ->
        may?(conn, required(controller, action))

      _outside_a_project ->
        true
    end
  end

  def init(options), do: options

  def call(conn, _options) do
    project = conn.assigns.current_project
    role = Roles.role(project.id, conn.assigns.current_user.id)

    route =
      Phoenix.Router.route_info(KeilaWeb.Router, conn.method, conn.path_info, conn.host)

    needed =
      case route do
        %{plug: controller, plug_opts: action} ->
          permission = required(controller, action)

          if permission == :edit and on_its_way?(controller, action, project.id, conn),
            do: :manage,
            else: permission

        _other ->
          :manage
      end

    if Roles.allows?(role, needed),
      do: assign(conn, :project_role, role),
      else: forbidden(conn)
  end

  defp forbidden(conn) do
    conn
    |> put_status(403)
    |> Phoenix.Controller.put_root_layout(html: false)
    |> Phoenix.Controller.put_layout(html: false)
    |> Phoenix.Controller.put_view(KeilaWeb.ErrorView)
    |> Phoenix.Controller.render("403.html")
    |> halt()
  end

  defp on_its_way?(KeilaWeb.EventController, action, project_id, conn)
       when action in @event_changes,
       do: live_event?(project_id, conn.path_params["id"])

  defp on_its_way?(KeilaWeb.EventAssistantController, :update, project_id, conn),
    do: live_event?(project_id, conn.path_params["id"])

  defp on_its_way?(KeilaWeb.EventMessageController, :update, project_id, conn),
    do: live_event?(project_id, conn.path_params["id"])

  defp on_its_way?(KeilaWeb.PollController, action, project_id, conn)
       when action in @poll_changes do
    case Keila.Polls.get_project_poll(project_id, conn.path_params["id"]) do
      nil -> false
      poll -> poll.state != :draft
    end
  end

  defp on_its_way?(KeilaWeb.TemplateController, :post_edit, project_id, conn),
    do: template_in_use?(project_id, conn.path_params["id"])

  defp on_its_way?(_controller, _action, _project_id, _conn), do: false

  defp live_event?(project_id, id) do
    case Keila.Events.get_project_event(project_id, id) do
      nil -> false
      event -> event.state != :draft or not is_nil(event.invitations_sent_at)
    end
  end

  # A template that a scheduled email or a published event uses changes what
  # goes out later.
  defp template_in_use?(project_id, id) do
    case Keila.Templates.Template.Id.cast(id) do
      {:ok, template_id} ->
        Keila.Repo.exists?(
          from(c in Keila.Mailings.Campaign,
            where:
              c.project_id == ^project_id and c.template_id == ^template_id and
                is_nil(c.sent_at) and not is_nil(c.scheduled_for)
          )
        ) or
          Keila.Repo.exists?(
            from(e in Keila.Events.Event,
              where:
                e.project_id == ^project_id and e.template_id == ^template_id and
                  e.state == :published
            )
          )

      _ ->
        false
    end
  end
end
