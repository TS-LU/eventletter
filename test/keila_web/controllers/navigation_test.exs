defmodule KeilaWeb.NavigationTest do
  use KeilaWeb.ConnCase

  alias Keila.{Events, Polls}

  setup %{conn: conn} do
    {root, user} = with_seed()
    %{conn: conn, root: root, user: user}
  end

  defp menu(html) do
    [menu] = Regex.run(~r{<nav\s+class="evm .*?</nav>}s, html)
    menu
  end

  defp project_links(conn, project_id) do
    [
      Routes.project_search_path(conn, :index, project_id),
      Routes.campaign_group_path(conn, :index, project_id),
      Routes.contact_path(conn, :index, project_id),
      Routes.segment_path(conn, :index, project_id),
      Routes.form_path(conn, :index, project_id),
      Routes.campaign_path(conn, :index, project_id),
      Routes.content_template_path(conn, :index, project_id),
      Routes.template_path(conn, :index, project_id),
      Routes.event_path(conn, :index, project_id),
      Routes.poll_path(conn, :index, project_id),
      Routes.event_type_path(conn, :index, project_id),
      Routes.event_template_path(conn, :index, project_id),
      Routes.project_settings_path(conn, :index, project_id),
      Routes.sender_path(conn, :index, project_id),
      Routes.theme_path(conn, :edit, project_id),
      Routes.api_key_path(conn, :index, project_id)
    ]
  end

  test "the project menu shows all four groups on every project page", %{conn: conn, user: user} do
    {conn, project} = with_login_and_project(conn, user: user)

    {:ok, event} =
      Events.create_event(project.id, %{"title" => "Meeting", "starts_at" => future()})

    for path <- [
          Routes.project_path(conn, :show, project.id),
          Routes.contact_path(conn, :index, project.id),
          Routes.event_path(conn, :show, project.id, event.id)
        ] do
      nav = conn |> get(path) |> html_response(200) |> menu()

      for {key, heading} <- [
            {"contacts", "Contacts"},
            {"newsletter", "Newsletter"},
            {"events", "Dates"},
            {"project", "Project"},
            {"account", "Account and info"}
          ] do
        assert nav =~ ~s|data-evm-group="#{key}"|
        assert nav =~ ~r{<span class="evm-text">\s*#{heading}\s*</span>}
      end

      assert nav =~ ~s|href="#{Routes.project_path(conn, :show, project.id)}"|
      assert nav =~ ~s|href="#{Routes.auth_path(conn, :logout)}"|
      assert nav =~ ~s|href="#{Routes.licence_path(conn, :index)}"|
      refute nav =~ "Keila"

      for link <- project_links(conn, project.id) do
        assert nav =~ ~s|href="#{link}"|, "#{link} missing in the menu of #{path}"
      end

      refute nav =~ Routes.user_admin_path(conn, :index)
      refute nav =~ Routes.shared_sender_admin_path(conn, :index)
    end
  end

  test "only the group of the current page is open", %{conn: conn, user: user} do
    {conn, project} = with_login_and_project(conn, user: user)

    for {path, open} <- [
          {Routes.project_path(conn, :show, project.id), nil},
          {Routes.contact_path(conn, :new, project.id), "contacts"},
          {Routes.campaign_path(conn, :index, project.id), "newsletter"},
          {Routes.poll_path(conn, :index, project.id), "events"},
          {Routes.sender_path(conn, :index, project.id), "project"},
          {Routes.account_path(conn, :edit), "account"}
        ] do
      nav = conn |> get(path) |> html_response(200) |> menu()

      open_groups =
        Regex.scan(~r{<details[^>]*data-evm-group="([a-z]+)"[^>]*>}, nav)
        |> Enum.filter(fn [tag, _] -> tag =~ ~r{\sopen[\s>]} end)
        |> Enum.map(fn [_, key] -> key end)

      assert open_groups == List.wrap(open), "open groups on #{path}: #{inspect(open_groups)}"

      expanded = Regex.scan(~r{aria-expanded="true"}, nav) |> length()
      assert expanded == length(List.wrap(open))
    end
  end

  test "only one entry is current in the account menu", %{conn: conn, root: root} do
    {conn, _project} = with_login_and_project(conn, user: root)
    notes = Routes.whats_new_path(conn, :index)
    licence = Routes.licence_path(conn, :index)
    keys = Routes.instance_key_path(conn, :index)

    for {path, current} <- [
          {notes, notes},
          {licence, licence},
          {"/account/two-factor", Routes.account_path(conn, :edit)},
          {keys, keys}
        ] do
      sections = KeilaWeb.EventletterMenu.account_sections(conn, true)
      items = Enum.flat_map(sections, & &1.items)

      active =
        Enum.filter(items, &KeilaWeb.EventletterMenu.active?(%{conn | request_path: path}, &1))

      assert [%{path: ^current}] = active
    end
  end

  test "the version page links the notes of newer releases", %{conn: conn, root: root} do
    previous = Application.fetch_env(:keila, :update_checks_enabled)
    Application.put_env(:keila, :update_checks_enabled, true)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:keila, :update_checks_enabled, value)
        :error -> Application.delete_env(:keila, :update_checks_enabled)
      end
    end)

    release =
      Keila.Instance.Release.new!(%{version: "999.0.0", published_at: "2026-12-01T10:00:00Z"})

    Keila.Instance.get_instance()
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.put_embed(:available_updates, [release])
    |> Keila.Repo.update!()

    {conn, _project} = with_login_and_project(conn, user: root)
    html = conn |> get(Routes.instance_admin_path(conn, :show)) |> html_response(200)

    assert html =~ "https://github.com/TS-LU/eventletter/releases/tag/v999.0.0"
  end

  test "dossiers are an entry of their own, pages of a group a nested list", %{
    conn: conn,
    user: user
  } do
    {conn, project} = with_login_and_project(conn, user: user)
    dossiers = Routes.campaign_group_path(conn, :index, project.id)

    nav =
      conn
      |> get(Routes.campaign_path(conn, :index, project.id))
      |> html_response(200)
      |> menu()

    [before_groups, _] = String.split(nav, ~s|data-evm-group="contacts"|)
    assert before_groups =~ ~s|href="#{dossiers}"|

    assert nav =~ ~s|<ul class="evm-list">|

    # Only the page of the current request shows its sub-pages
    assert [_] = Regex.scan(~r{<ul class="evm-sublist">}, nav)
    assert nav =~ ~s|href="#{Routes.campaign_path(conn, :new, project.id)}"|
    refute nav =~ ~s|href="#{Routes.template_path(conn, :new, project.id)}"|

    assert nav =~ ~r{href="#{Routes.campaign_path(conn, :index, project.id)}"[^>]*aria-current}
  end

  test "admin entries are only shown to admins", %{conn: conn, root: root} do
    {conn, project} = with_login_and_project(conn, user: root)

    nav =
      conn |> get(Routes.project_path(conn, :show, project.id)) |> html_response(200) |> menu()

    assert nav =~ ~s|href="#{Routes.user_admin_path(conn, :index)}"|
    assert nav =~ ~s|href="#{Routes.shared_sender_admin_path(conn, :index)}"|
    assert nav =~ "Shared Senders"
    assert nav =~ ~s|href="#{Routes.instance_admin_path(conn, :show)}"|
  end

  test "the overview shows the cards in four groups with the numbers of this project", %{
    conn: conn,
    user: user
  } do
    {conn, project} = with_login_and_project(conn, user: user)
    {:ok, other} = Keila.Projects.create_project(user.id, params(:project))

    {:ok, _} = Events.create_event(project.id, %{"title" => "Meeting", "starts_at" => future()})
    {:ok, _} = Events.create_event(project.id, %{"title" => "Party", "starts_at" => future()})
    {:ok, _} = Events.create_event(other.id, %{"title" => "Other", "starts_at" => future()})

    {:ok, cancelled} =
      Events.create_event(project.id, %{"title" => "Off", "starts_at" => future()})

    {:ok, _} = Events.cancel_event(cancelled, :system)
    {:ok, _} = Events.create_event(project.id, %{"title" => "Past", "starts_at" => past()})

    open_poll!(other)
    open_poll!(other)

    html = conn |> get(Routes.project_path(conn, :show, project.id)) |> html_response(200)

    for id <- ~w(overview-contacts overview-newsletter overview-events overview-project) do
      assert html =~ ~s|<h2 id="#{id}"|
    end

    main = html |> String.split(~s|<p class="evh-label">|) |> List.last()

    for link <- project_links(conn, project.id) do
      assert main =~ ~s|href="#{link}"|, "#{link} missing on the overview"
    end

    assert Regex.scan(~r{class="overview-tile"}, main) |> length() ==
             length(project_links(conn, project.id)) + 2

    assert main =~ "2 upcoming events"
    assert main =~ "0 open polls"

    html = conn |> get(Routes.project_path(conn, :show, other.id)) |> html_response(200)
    assert html =~ "1 upcoming event"
    assert html =~ "2 open polls"
  end

  test "setup hints only appear while a sender or contacts are missing", %{
    conn: conn,
    user: user
  } do
    {conn, project} = with_login_and_project(conn, user: user)
    path = Routes.project_path(conn, :show, project.id)

    assert conn |> get(path) |> html_response(200) =~ "bg-onboarding"

    insert!(:mailings_sender, project_id: project.id)
    insert!(:contact, project_id: project.id)

    refute conn |> get(path) |> html_response(200) =~ "bg-onboarding"
  end

  defp future, do: DateTime.utc_now() |> DateTime.add(10 * 86_400) |> DateTime.truncate(:second)
  defp past, do: DateTime.utc_now() |> DateTime.add(-10 * 86_400) |> DateTime.truncate(:second)

  defp open_poll!(project) do
    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "When?",
        "time_zone" => "Europe/Luxembourg",
        "options" => [%{"starts_at" => future()}]
      })

    {:ok, poll} = Polls.open_poll(poll)
    poll
  end
end
