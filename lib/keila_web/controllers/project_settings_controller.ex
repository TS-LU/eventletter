defmodule KeilaWeb.ProjectSettingsController do
  @moduledoc """
  Settings of a project in tabs (ADR 0019). The name and deleting stay with
  Keila's page; theme, senders and reminders have their own pages and are
  linked.
  """
  use KeilaWeb, :controller

  alias Keila.Exports
  alias Keila.Mcp.PersonalData
  alias Keila.ProjectSettings
  alias Keila.Roles

  @tabs ~w(general texts sending appointments privacy data members)

  @doc "The tabs in the order they are shown."
  @spec tabs() :: [String.t()]
  def tabs, do: @tabs

  def index(conn, _params),
    do:
      redirect(conn,
        to: Routes.project_settings_path(conn, :show, current_project(conn).id, "general")
      )

  def show(conn, %{"tab" => tab}) when tab in @tabs do
    settings = ProjectSettings.get_or_new(current_project(conn).id)
    render_tab(conn, tab, ProjectSettings.change(settings))
  end

  def show(conn, _params), do: index(conn, %{})

  def update(conn, %{"tab" => "texts", "settings" => params}) do
    project = current_project(conn)

    case save_settings(
           project.id,
           Map.take(params, ["language", "signature", "footer_text"])
         ) do
      {:ok, _settings} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Settings saved."))
        |> redirect(to: Routes.project_settings_path(conn, :show, project.id, "texts"))

      {:error, changeset} ->
        conn |> put_status(400) |> render_tab("texts", changeset)
    end
  end

  def update(conn, %{"tab" => "sending", "settings" => params}) do
    save(conn, "sending", Map.take(params, ["default_sender_id", "default_template_id"]))
  end

  def update(conn, %{"tab" => "appointments", "settings" => params}) do
    save(conn, "appointments", Map.take(params, ["time_zone", "appointment_language"]))
  end

  # Names and answers for AI assistants (ADR 0043)
  def update(conn, %{"tab" => "privacy", "assistant" => %{"on" => "false"}}) do
    {:ok, _settings} =
      PersonalData.switch_off(current_project(conn).id, conn.assigns.current_user)

    assistant_done(conn, :info, dgettext("eventletter", "Settings saved."))
  end

  def update(conn, %{"tab" => "privacy", "assistant" => params}) when is_map(params) do
    case PersonalData.switch_on(current_project(conn).id, params, conn.assigns.current_user) do
      {:ok, _settings} ->
        assistant_done(conn, :info, dgettext("eventletter", "Settings saved."))

      {:error, :unavailable} ->
        assistant_done(conn, :error, dgettext("eventletter", "This is not available."))

      {:error, _unconfirmed_or_changeset} ->
        assistant_done(
          conn,
          :error,
          dgettext(
            "eventletter",
            "Not switched on: name the provider and confirm all three points."
          )
        )
    end
  end

  # Privacy by default (ADR 0032): who is responsible, the purpose of the
  # organisation, the retention period. The purposes arrive as a list and are
  # saved only when the list is part of the form.
  def update(conn, %{"tab" => "privacy", "settings" => params}) do
    project = current_project(conn)

    fields =
      ~w(data_controller data_controller_address data_controller_email supervisory_authority
         dpo_appointed dpo_contact privacy_url retention_months retention_reason
         last_name_optional organisation_purposes)

    params = Map.take(params, fields)

    case Keila.Privacy.save(project.id, params, conn.assigns.current_user) do
      {:ok, _settings} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Settings saved."))
        |> redirect(to: Routes.project_settings_path(conn, :show, project.id, "privacy"))

      {:error, changeset} ->
        conn |> put_status(400) |> render_tab("privacy", changeset)
    end
  end

  def update(conn, %{"tab" => "data", "settings" => params}) do
    project = current_project(conn)
    user = conn.assigns.current_user

    # Only administrators change the level of exports.
    fields = ["trash_days", "poll_retention_months", "tracking_level", "tracking_retention_days"]

    params =
      if conn.assigns[:is_admin?] == true,
        do: Map.take(params, fields ++ ["export_level", "confirm_loosen"]),
        else: Map.take(params, fields)

    case update_data(project.id, params, user) do
      {:ok, _settings} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Settings saved."))
        |> redirect(to: Routes.project_settings_path(conn, :show, project.id, "data"))

      {:error, {:confirmation_required, changeset}} ->
        conn
        |> put_status(400)
        |> put_flash(
          :error,
          dgettext("eventletter", "Please confirm that exports may contain more data.")
        )
        |> render_tab("data", changeset)

      {:error, changeset} ->
        conn |> put_status(400) |> render_tab("data", changeset)
    end
  end

  # Members and their roles (ADR 0028). Only administrators add members, as
  # only they may know which accounts exist.
  def update(conn, %{"tab" => "members", "member" => %{"email" => email} = member}) do
    if conn.assigns[:is_admin?] == true do
      result = Roles.add_member(current_project(conn), email, role_param(member))
      members_done(conn, result, dgettext("eventletter", "Member added."))
    else
      members_done(conn, {:error, :admin_only}, nil)
    end
  end

  def update(conn, %{"tab" => "members", "user_id" => user_id, "role" => _} = params) do
    result =
      with {:ok, user_id} <- cast_user_id(user_id) do
        Roles.set_role(current_project(conn), user_id, role_param(params))
        |> tap(fn _ -> KeilaWeb.LiveAuth.recheck(user_id) end)
      end

    members_done(conn, result, dgettext("eventletter", "Settings saved."))
  end

  def update(conn, %{"tab" => "members", "remove_user_id" => user_id}) do
    result =
      with {:ok, user_id} <- cast_user_id(user_id) do
        Roles.remove_member(current_project(conn), user_id)
        |> tap(fn _ -> KeilaWeb.LiveAuth.recheck(user_id) end)
      end

    members_done(conn, result, dgettext("eventletter", "Member removed."))
  end

  def update(conn, _params), do: index(conn, %{})

  defp assistant_done(conn, kind, message) do
    path = Routes.project_settings_path(conn, :show, current_project(conn).id, "privacy")
    conn |> put_flash(kind, message) |> redirect(to: path <> "#assistants")
  end

  # The level and its log entry are written together, with the level read
  # under the lock of the project.
  defp update_data(project_id, params, user) do
    ProjectSettings.locked(project_id, fn ->
      {confirmation, attrs} = Map.pop(params, "confirm_loosen")
      current = ProjectSettings.get_or_new(project_id)
      changeset = ProjectSettings.change(current, attrs)
      old = Exports.effective(current.export_level)
      new = Exports.effective(Ecto.Changeset.get_field(changeset, :export_level))

      if changeset.valid? and Exports.looser?(new, old) and confirmation != "true" do
        {:error, {:confirmation_required, changeset}}
      else
        with {:ok, settings} <- ProjectSettings.update(project_id, attrs) do
          if new != old, do: Exports.log_level(project_id, user, old, new)
          {:ok, settings}
        end
      end
    end)
  end

  # An unknown role is the one with the fewest rights.
  defp role_param(%{"role" => role}),
    do: Enum.find(Roles.roles(), :reader, &(to_string(&1) == role))

  defp role_param(_params), do: :reader

  defp cast_user_id(user_id) do
    # cast/1 takes any text, so the form of the ID is checked with decode/1
    case Keila.Auth.User.Id.decode(to_string(user_id)) do
      {:ok, _} -> {:ok, to_string(user_id)}
      _ -> {:error, :not_a_member}
    end
  end

  # Somebody who gave up their own responsibility has no settings any more.
  defp members_done(conn, :ok, message) do
    project = current_project(conn)
    conn = put_flash(conn, :info, message)

    cond do
      Keila.Projects.get_user_project(conn.assigns.current_user.id, project.id) == nil ->
        redirect(conn, to: Routes.project_path(conn, :index))

      Roles.role(project.id, conn.assigns.current_user.id) != :responsible ->
        redirect(conn, to: Routes.project_path(conn, :show, project.id))

      true ->
        redirect(conn, to: Routes.project_settings_path(conn, :show, project.id, "members"))
    end
  end

  defp members_done(conn, {:error, reason}, _message) do
    project = current_project(conn)

    conn
    |> put_flash(:error, members_error(reason))
    |> redirect(to: Routes.project_settings_path(conn, :show, project.id, "members"))
  end

  defp members_error(:unknown_user),
    do:
      dgettext(
        "eventletter",
        "There is no account with this email address. Create the user first."
      )

  defp members_error(:already_member),
    do: dgettext("eventletter", "This user is already a member of the project.")

  defp members_error(:last_responsible),
    do: dgettext("eventletter", "A project needs at least one responsible member.")

  defp members_error(:not_a_member),
    do: dgettext("eventletter", "This user is not a member of the project.")

  defp members_error(:admin_only),
    do: dgettext("eventletter", "Only administrators add members.")

  defp save_settings(project_id, params) do
    ProjectSettings.locked(project_id, fn -> ProjectSettings.update(project_id, params) end)
  end

  defp save(conn, tab, params) do
    project = current_project(conn)

    case save_settings(project.id, params) do
      {:ok, _settings} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Settings saved."))
        |> redirect(to: Routes.project_settings_path(conn, :show, project.id, tab))

      {:error, changeset} ->
        conn |> put_status(400) |> render_tab(tab, changeset)
    end
  end

  defp render_tab(conn, tab, changeset) do
    project = current_project(conn)

    conn
    |> assign(
      :senders,
      if(tab == "sending", do: Keila.Mailings.get_project_senders(project.id), else: [])
    )
    |> assign(
      :templates,
      if(tab == "sending", do: Keila.Templates.get_project_templates(project.id), else: [])
    )
    |> assign(:tab, tab)
    |> assign(:export_log, export_log(conn, tab, project))
    |> assign(
      :cleanups,
      if(tab == "data", do: Keila.Tracking.Retention.list_cleanups(project.id), else: [])
    )
    |> assign(
      :privacy_log,
      if(tab == "privacy", do: Keila.Privacy.list_log(project.id), else: [])
    )
    |> assign(
      :retrievals,
      if(tab == "privacy", do: PersonalData.list_retrievals(project.id), else: [])
    )
    |> assign(:members, if(tab == "members", do: Roles.members(project), else: []))
    |> assign(:changeset, changeset)
    |> put_meta(:title, dgettext("eventletter", "Project settings"))
    |> render("#{tab}.html")
  end

  # The log names people, so only administrators see it.
  defp export_log(conn, "data", project) do
    if conn.assigns[:is_admin?] == true, do: Exports.list_log(project.id), else: []
  end

  defp export_log(_conn, _tab, _project), do: []

  defp current_project(conn), do: conn.assigns.current_project
end
