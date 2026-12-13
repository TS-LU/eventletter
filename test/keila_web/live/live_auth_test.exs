defmodule KeilaWeb.LiveAuthTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint
  import Phoenix.LiveViewTest

  alias Keila.{ContentTemplates, Mailings, Roles}

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    base = "/projects/#{project.id}"

    sender = insert!(:mailings_sender, project_id: project.id)
    campaign = insert!(:mailings_campaign, project_id: project.id, sender_id: sender.id)

    sent =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        sent_at: ~U[2026-01-01 10:00:00Z]
      )

    form = insert!(:contacts_form, project_id: project.id)
    segment = insert!(:contacts_segment, project_id: project.id)

    {:ok, template} =
      Keila.Templates.create_template(project.id, %{"name" => "Layout", "type" => "text"})

    {:ok, content_template} =
      ContentTemplates.create_template_from_campaign(campaign, "Template")

    pages = [
      "#{base}/senders/new",
      "#{base}/senders/#{sender.id}/edit",
      "#{base}/forms/#{form.id}",
      "#{base}/segments/#{segment.id}",
      "#{base}/templates/#{template.id}",
      "#{base}/layouts/new",
      "#{base}/content-templates/#{content_template.id}",
      "#{base}/campaigns/#{campaign.id}",
      "#{base}/campaigns/#{sent.id}/stats",
      "#{base}/contacts/import"
    ]

    {:ok,
     conn: conn,
     project: project,
     user: user,
     sender: sender,
     content_template: content_template,
     pages: pages}
  end

  # Takes the rights of the signed-in user away. Another member stays
  # responsible.
  defp take_away(change, %{project: project, user: user}) do
    other = insert!(:activated_user)
    :ok = Roles.add_member(project, other.email, :responsible)

    case change do
      :removed -> :ok = Roles.remove_member(project, user.id)
      :demoted -> :ok = Roles.set_role(project, user.id, :helper)
    end
  end

  defp sign_out(conn),
    do: Keila.Auth.find_and_delete_token(get_session(conn, :token), "web.session")

  # The loaded page, connected with another browser session.
  defp with_session(page, session), do: put_in(page.private[:plug_session], session)

  defp refused(page) do
    assert {:error, {:redirect, %{to: "/auth/login"}}} = live(page)
  end

  defp load(conn, pages) do
    Enum.map(pages, fn path ->
      page = get(conn, path)
      assert page.status == 200, path
      page
    end)
  end

  test "every editor connects for its user", %{conn: conn, pages: pages} do
    for page <- load(conn, pages) do
      assert {:ok, _view, _html} = live(page)
    end
  end

  test "a loaded page of somebody removed does not connect", %{conn: conn} = context do
    loaded = load(conn, context.pages)
    take_away(:removed, context)

    Enum.each(loaded, &refused/1)
  end

  test "a loaded page connects with a lesser role only if it may still be opened",
       %{conn: conn} = context do
    loaded = load(conn, context.pages)
    take_away(:demoted, context)

    for {path, page} <- Enum.zip(context.pages, loaded) do
      # Somebody who helps may still see the numbers of a sent email.
      if String.ends_with?(path, "/stats"),
        do: assert({:ok, _view, _html} = live(page)),
        else: refused(page)
    end
  end

  test "a loaded page does not connect after signing out", %{conn: conn, pages: pages} do
    loaded = load(conn, pages)
    sign_out(conn)

    Enum.each(loaded, &refused/1)
  end

  test "a loaded page does not connect without a sign-in", %{conn: conn, pages: pages} do
    for page <- load(conn, pages) do
      refused(with_session(page, %{}))
    end
  end

  test "a loaded page does not connect for another person", %{conn: conn, pages: pages} do
    other = with_login(build_conn(), user: insert!(:activated_user))

    for page <- load(conn, pages) do
      refused(with_session(page, get_session(other)))
    end
  end

  describe "an open editor" do
    test "stops at the next action of somebody removed", %{conn: conn} = context do
      %{project: project, sender: sender} = context
      {:ok, view, _html} = live(conn, "/projects/#{project.id}/senders/#{sender.id}/edit")
      take_away(:removed, context)

      view |> render_hook("save", %{"sender" => %{"name" => "Changed"}})

      assert_redirect(view, "/auth/login")
      assert Mailings.get_sender(sender.id).name == sender.name
    end

    test "stops at the next action after signing out", %{conn: conn} = context do
      %{project: project, content_template: template} = context
      path = "/projects/#{project.id}/content-templates/#{template.id}"
      {:ok, view, _html} = live(conn, path)
      sign_out(conn)

      render_hook(view, "save", %{"content_template" => %{"name" => "Changed"}})

      assert_redirect(view, "/auth/login")
      assert ContentTemplates.get_project_template(project.id, template.id).name == "Template"
    end

    test "leaves when another member removes its user", context do
      %{conn: conn, project: project, sender: sender} = context
      other = insert!(:activated_user)
      :ok = Roles.add_member(project, other.email, :responsible)
      other_conn = with_login(build_conn(), user: other)
      {:ok, view, _html} = live(other_conn, "/projects/#{project.id}/senders/#{sender.id}/edit")

      put(conn, "/projects/#{project.id}/settings/members", %{"remove_user_id" => other.id})

      assert_redirect(view, "/auth/login")
    end

    test "leaves when its browser session signs out", context do
      %{conn: conn, project: project, sender: sender, user: user} = context
      path = "/projects/#{project.id}/senders/#{sender.id}/edit"
      {:ok, view, _html} = live(conn, path)
      {:ok, elsewhere, _html} = live(with_login(build_conn(), user: user), path)

      get(conn, "/auth/logout")

      assert_redirect(view, "/auth/login")
      # Another sign-in of the same person stays as it is.
      assert render(elsewhere) =~ sender.name
    end
  end
end
