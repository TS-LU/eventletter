defmodule KeilaWeb.ProjectController do
  use KeilaWeb, :controller
  alias Keila.{Projects, Contacts}
  import Ecto.Changeset
  require Ecto.Query

  # Eventletter: after the sign-in, back to the connection of an AI assistant
  plug KeilaWeb.Mcp.SignInReturn when action == :index

  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, _params) do
    projects = Projects.get_user_projects(conn.assigns.current_user.id)

    conn
    |> assign(:projects, projects)
    # Eventletter: figures for the cards of the list
    |> assign(:summaries, Keila.ProjectOverview.summaries(projects))
    |> render("index.html")
  end

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, _) do
    project = conn.assigns.current_project

    conn
    |> put_meta(:title, project.name)
    |> put_project_counts(project)
    # Eventletter: the next event and what happened last (ProjectHome)
    |> assign(:home, Keila.ProjectHome.load(project.id))
    |> render("show.html")
  end

  defp put_project_counts(conn, project) do
    conn
    # Eventletter: counted in the database, without reading the contents
    |> assign(:senders_count, count(Keila.Mailings.Sender, project))
    |> assign(:contacts_count, Contacts.get_project_contacts_count(project.id))
    |> assign(:forms_count, count(Keila.Contacts.Form, project))
    |> assign(:templates_count, count(Keila.Templates.Template, project))
    |> assign(:campaigns_count, count(Keila.Mailings.Campaign, project))
    # Eventletter: numbers for the cards of events and date polls
    |> assign(:upcoming_events_count, Keila.Events.count_upcoming_events(project.id))
    |> assign(:open_polls_count, Keila.Polls.count_open_polls(project.id))
  end

  defp count(schema, project),
    do: schema |> Ecto.Query.where(project_id: ^project.id) |> Keila.Repo.aggregate(:count)

  @spec new(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def new(conn, _params) do
    conn
    |> render_new(change(%Projects.Project{}))
  end

  @spec post_new(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_new(conn, params) do
    user = conn.assigns.current_user

    # Eventletter: the purpose of the organisation must be answered (ADR 0032).
    case parse_purposes(params["purposes"]) do
      {:ok, purposes} ->
        case create_with_purposes(user, params["project"] || %{}, purposes) do
          {:ok, project} ->
            redirect(conn, to: Routes.project_path(conn, :show, project.id))

          {:error, :privacy} ->
            conn
            |> put_flash(:error, dgettext("eventletter", "The project could not be saved."))
            |> render_new(
              400,
              cast(%Projects.Project{}, params["project"] || %{}, [:name]),
              selected_purposes(params["purposes"])
            )

          {:error, changeset} ->
            render_new(conn, 400, changeset, selected_purposes(params["purposes"]))
        end

      :error ->
        changeset = cast(%Projects.Project{}, params["project"] || %{}, [:name])

        conn
        |> assign(:purpose_error, true)
        |> render_new(400, changeset, selected_purposes(params["purposes"]))
    end
  end

  # "none" is its own answer and cannot be combined with a purpose.
  defp parse_purposes(["none"]), do: {:ok, []}

  defp parse_purposes([_ | _] = list) do
    if Enum.all?(list, &(&1 in Keila.Privacy.purposes())), do: {:ok, list}, else: :error
  end

  defp parse_purposes(_), do: :error

  defp selected_purposes(list) when is_list(list), do: Enum.filter(list, &is_binary/1)
  defp selected_purposes(_), do: []

  # Eventletter: project and purpose are saved together (ADR 0032)
  defp create_with_purposes(user, attrs, purposes) do
    Keila.Repo.transaction(fn ->
      with {:ok, project} <- Projects.create_project(user.id, attrs) do
        case Keila.Privacy.save(project.id, %{"organisation_purposes" => purposes}, user) do
          {:ok, _settings} -> project
          {:error, _reason} -> Keila.Repo.rollback(:privacy)
        end
      else
        {:error, changeset} -> Keila.Repo.rollback(changeset)
      end
    end)
  end

  defp render_new(conn, status \\ 200, changeset, purposes \\ []) do
    conn
    |> put_status(status)
    |> assign(:purposes, purposes)
    |> assign(:changeset, changeset)
    |> put_meta(:title, gettext("New Project"))
    |> render("new.html")
  end

  @spec edit(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def edit(conn, _) do
    project = conn.assigns.current_project
    render_edit(conn, change(project))
  end

  @spec post_edit(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_edit(conn, params) do
    project = conn.assigns.current_project

    case Projects.update_project(project.id, params["project"] || %{}) do
      {:ok, _project} -> redirect(conn, to: Routes.project_path(conn, :show, project.id))
      {:error, changeset} -> render_edit(conn, 400, changeset)
    end
  end

  defp render_edit(conn, status \\ 200, changeset) do
    conn
    |> put_status(status)
    |> put_meta(:title, gettext("Edit %{project_name}", project_name: changeset.data.name))
    |> assign(:changeset, changeset)
    |> render("edit.html")
  end

  @spec delete(Plug.Conn.t(), any) :: Plug.Conn.t()
  def delete(conn, _) do
    project = conn.assigns.current_project
    changeset = change({project, %{delete_confirmation: :string}})
    render_delete(conn, changeset)
  end

  def post_delete(conn, params) do
    project = conn.assigns.current_project

    changeset =
      change({project, %{delete_confirmation: :string}})
      |> cast(params["project"] || %{}, [:delete_confirmation])
      |> validate_required([:delete_confirmation])
      |> validate_inclusion(:delete_confirmation, [project.name])

    if changeset.valid? do
      Projects.delete_project(project.id)
      redirect(conn, to: Routes.project_path(conn, :index))
    else
      {:error, changeset} = apply_action(changeset, :update)
      render_delete(conn, 400, changeset)
    end
  end

  defp render_delete(conn, status \\ 200, changeset) do
    project = conn.assigns.current_project

    conn
    |> put_status(status)
    |> put_meta(:title, gettext("Delete %{project_name}", project_name: project.name))
    |> assign(:changeset, changeset)
    |> render("delete.html")
  end
end
