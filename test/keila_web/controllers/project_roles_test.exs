defmodule KeilaWeb.ProjectRolesTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint
  import Phoenix.LiveViewTest

  alias Keila.Events
  alias Keila.Roles

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    sender = insert!(:mailings_sender, project_id: project.id)

    draft =
      insert!(:mailings_campaign, project_id: project.id, sender_id: sender.id, subject: "Draft")

    scheduled =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        subject: "Scheduled",
        scheduled_for: ~U[2099-01-01 10:00:00Z]
      )

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Meeting",
        "starts_at" => ~U[2099-03-02 18:00:00Z],
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in",
        "sender_id" => sender.id
      })

    {:ok,
     conn: conn, project: project, user: user, draft: draft, scheduled: scheduled, event: event}
  end

  # Gives the signed-in user this role. Another member stays responsible.
  defp as(role, %{project: project, user: user}) do
    other = insert!(:activated_user)
    :ok = Roles.add_member(project, other.email, :responsible)
    :ok = Roles.set_role(project, user.id, role)
  end

  defp status(conn, method, path, params \\ %{}),
    do: dispatch(conn, @endpoint, method, path, params).status

  describe "the context" do
    test "a member without a stored role is responsible", %{project: project, user: user} do
      assert Roles.role(project.id, user.id) == :responsible
      assert [%{role: :responsible}] = Roles.members(project)
    end

    test "without its stored role a member is responsible again",
         %{project: project, user: user} = context do
      as(:reader, context)
      assert Roles.role(project.id, user.id) == :reader

      Keila.Repo.delete_all(Keila.Roles.ProjectRole)

      assert Roles.role(project.id, user.id) == :responsible
    end

    test "keeps one responsible member", %{project: project, user: user} do
      assert Roles.set_role(project, user.id, :reader) == {:error, :last_responsible}
      assert Roles.remove_member(project, user.id) == {:error, :last_responsible}
    end

    test "adds, changes and removes a member", %{project: project} do
      other = insert!(:activated_user)

      assert Roles.add_member(project, " #{other.email} ", :helper) == :ok
      assert Roles.role(project.id, other.id) == :helper
      assert Roles.add_member(project, other.email, :reader) == {:error, :already_member}
      assert Roles.add_member(project, "nobody@example.org", :reader) == {:error, :unknown_user}
      assert Roles.set_role(project, other.id, :editor) == :ok
      assert Roles.role(project.id, other.id) == :editor
      assert Roles.remove_member(project, other.id) == :ok
      assert Keila.Projects.get_user_project(other.id, project.id) == nil
      assert Roles.set_role(project, other.id, :editor) == {:error, :not_a_member}
    end
  end

  describe "a responsible member" do
    test "opens everything", %{conn: conn, project: project} do
      for path <- ["contacts", "settings/members", "senders", "api_keys", "trash", "events"] do
        assert status(conn, :get, "/projects/#{project.id}/#{path}") == 200, path
      end
    end
  end

  describe "what is measured in newsletters" do
    test "is chosen by a responsible member", %{conn: conn, project: project} do
      params = %{"settings" => %{"tracking_level" => "counted"}}

      assert status(conn, :put, "/projects/#{project.id}/settings/data", params) == 302
      assert Keila.ProjectSettings.get_or_new(project.id).tracking_level == "counted"
    end
  end

  describe "a member who edits" do
    setup context, do: as(:editor, context)

    test "prepares drafts", %{conn: conn, project: project, draft: draft, event: event} do
      base = "/projects/#{project.id}"

      assert status(conn, :get, "#{base}/campaigns/#{draft.id}") == 200
      assert status(conn, :get, "#{base}/events/new") == 200
      assert status(conn, :get, "#{base}/events/#{event.id}/edit") == 200
      assert status(conn, :get, "#{base}/contacts") == 200
    end

    test "contact administration links require manage", %{conn: conn, project: project} do
      base = "/projects/#{project.id}"
      insert!(:contact, project_id: project.id)
      page = conn |> get(base <> "/contacts") |> html_response(200)

      for suffix <- ~w(export import new) do
        refute page =~ ~s(href="#{base}/contacts/#{suffix}")
        assert status(conn, :get, "#{base}/contacts/#{suffix}") == 403
      end
    end

    test "does not send, delete or change settings", context do
      %{conn: conn, project: project, event: event} = context
      base = "/projects/#{project.id}"

      assert status(conn, :post, "#{base}/events/#{event.id}/send") == 403
      assert status(conn, :delete, "#{base}/campaigns") == 403
      assert status(conn, :get, "#{base}/settings/general") == 403

      params = %{"settings" => %{"tracking_level" => "counted"}}
      assert status(conn, :put, "#{base}/settings/data", params) == 403
      assert Keila.ProjectSettings.get_or_new(project.id).tracking_level == nil
      assert status(conn, :get, "#{base}/senders") == 403
      assert status(conn, :get, "#{base}/api_keys") == 403
      assert status(conn, :get, "#{base}/contacts/export") == 403
      assert status(conn, :get, "#{base}/contacts/import") == 403
      assert status(conn, :put, "#{base}/settings/members", %{"remove_user_id" => "1"}) == 403
    end

    test "does not change an event that is already out", context do
      %{conn: conn, project: project, event: event} = context
      path = "/projects/#{project.id}/events/#{event.id}"

      Keila.Repo.update!(Ecto.Changeset.change(event, state: :published))

      assert status(conn, :put, path, %{"event" => %{"title" => "Other"}}) == 403

      assistant = "/projects/#{project.id}/assistant/event/#{event.id}/basics"
      assert status(conn, :put, assistant, %{"event" => %{"title" => "Other"}}) == 403
    end

    test "sees a scheduled email but does not edit it", context do
      %{conn: conn, project: project, scheduled: scheduled} = context
      base = "/projects/#{project.id}/campaigns/#{scheduled.id}"

      assert redirected_to(get(conn, base)) == "#{base}/view"
    end

    test "has no send button and cannot send over the connection", context do
      %{conn: conn, project: project, draft: draft} = context
      {:ok, view, html} = live(conn, "/projects/#{project.id}/campaigns/#{draft.id}")

      refute html =~ "dialog: 'send'"
      refute has_element?(view, "button[form='delete-form-#{draft.id}']")
      refute has_element?(view, "form[id='delete-form-#{draft.id}']")

      render_hook(view, "send", %{})

      assert %{sent_at: nil, scheduled_for: nil} = Keila.Mailings.get_campaign(draft.id)
    end
  end

  describe "an editor that is open" do
    setup context, do: as(:editor, context)

    test "changes nothing once the email is scheduled", context do
      %{conn: conn, project: project, draft: draft} = context
      {:ok, view, _html} = live(conn, "/projects/#{project.id}/campaigns/#{draft.id}")

      Keila.Repo.update!(Ecto.Changeset.change(draft, scheduled_for: ~U[2099-01-01 10:00:00Z]))
      render_hook(view, "save", %{"campaign" => %{"subject" => "Changed"}})

      assert Keila.Mailings.get_campaign(draft.id).subject == "Draft"
    end

    test "follows a change of the role", context do
      %{conn: conn, project: project, user: user, draft: draft} = context
      {:ok, view, _html} = live(conn, "/projects/#{project.id}/campaigns/#{draft.id}")

      :ok = Roles.set_role(project, user.id, :reader)
      render_hook(view, "save", %{"campaign" => %{"subject" => "Changed"}})

      assert Keila.Mailings.get_campaign(draft.id).subject == "Draft"
    end
  end

  describe "a member who helps" do
    setup context, do: as(:helper, context)

    test "offers attendance but no edit link", %{conn: conn, project: p, event: e} do
      path = "/projects/#{p.id}/events/#{e.id}"
      page = conn |> get(path) |> html_response(200)
      refute page =~ ~s(href="#{path}/edit")
      assert page =~ ~s(href="#{path}/attendance")
      assert status(conn, :get, path <> "/edit") == 403
    end

    test "sees participants, and no contacts or drafts", context do
      %{conn: conn, project: project, event: event, draft: draft} = context
      base = "/projects/#{project.id}"

      assert status(conn, :get, "#{base}/events/#{event.id}") == 200
      assert status(conn, :get, "#{base}/events/#{event.id}/attendance") == 200
      assert status(conn, :get, "#{base}/events/#{event.id}/edit") == 403
      assert status(conn, :get, "#{base}/contacts") == 403
      assert status(conn, :get, "#{base}/campaigns/#{draft.id}") == 403
    end
  end

  describe "the members tab for the other roles" do
    for role <- [:editor, :helper] do
      test "is closed to #{role}", %{conn: conn, project: project, user: user} = context do
        as(unquote(role), context)
        path = "/projects/#{project.id}/settings/members"

        for params <- [
              %{"user_id" => to_string(user.id), "role" => "responsible"},
              %{"remove_user_id" => to_string(user.id)},
              %{"member" => %{"email" => user.email, "role" => "responsible"}}
            ] do
          assert status(conn, :put, path, params) == 403
        end

        assert Roles.role(project.id, user.id) == unquote(role)
      end
    end
  end

  describe "a key of the API" do
    test "of a member who is not responsible is refused",
         %{project: project, user: user} = context do
      {:ok, key} = Keila.Auth.create_api_key(user.id, project.id, "test")

      request = fn ->
        Phoenix.ConnTest.build_conn()
        |> put_req_header("authorization", "Bearer #{key.key}")
        |> get(Routes.api_sender_path(KeilaWeb.Endpoint, :index))
      end

      assert request.().status == 200

      as(:editor, context)

      assert request.().status == 403
    end
  end

  describe "a member who reads" do
    setup context, do: as(:reader, context)

    test "sees lists and numbers, and no people", context do
      %{conn: conn, project: project, event: event} = context
      base = "/projects/#{project.id}"

      assert status(conn, :get, base) == 200
      assert status(conn, :get, "#{base}/events") == 200
      assert status(conn, :get, "#{base}/events/#{event.id}") == 403
      assert status(conn, :get, "#{base}/contacts") == 403
      assert status(conn, :post, "#{base}/events", %{}) == 403
    end

    test "gets a menu and a start page without what it may not open", context do
      %{conn: conn, project: project} = context
      html = conn |> get("/projects/#{project.id}") |> html_response(200)
      base = "/projects/#{project.id}"

      assert html =~ ~s(href="#{base}/events")
      refute html =~ ~s(href="#{base}/contacts")
      refute html =~ ~s(href="#{base}/senders")
      refute html =~ ~s(href="#{base}/campaigns/new")
      refute html =~ ~s(href="#{base}/events/new")
    end

    test "gets the page that says why", %{conn: conn, project: project} do
      conn = get(conn, "/projects/#{project.id}/contacts")

      assert html_response(conn, 403) =~ "Your role in this project does not allow this."
    end
  end

  describe "replies and answers of other people" do
    setup %{project: project, event: event} do
      contact = insert!(:contact, project_id: project.id)
      {:ok, _} = Events.add_participants(event, [contact.id], :system)
      [participant] = Events.get_event_participants(event)

      {:ok, poll} =
        Keila.Polls.create_poll(project.id, %{
          "kind" => "helpers",
          "title" => "Summer party",
          "options" => [
            %{"label" => "Cake stall", "starts_at" => "2030-06-01T14:00:00Z", "capacity" => "3"}
          ]
        })

      {:ok, _} = Keila.Polls.add_participants(poll, [contact.id])
      {:ok, poll} = Keila.Polls.open_poll(poll)
      [poll_participant] = Keila.Polls.get_poll_participants(poll)
      [option] = poll.options

      {:ok,
       participant: participant, poll: poll, poll_participant: poll_participant, option: option}
    end

    test "a member who helps may not enter them", context do
      as(:helper, context)
      %{conn: conn, project: project, event: event, participant: participant} = context
      %{poll: poll, poll_participant: poll_participant, option: option} = context
      before_state = Events.get_event_participant(event, participant.id).state
      before_answers = Keila.Polls.answers_of(poll_participant)

      base = "/projects/#{project.id}"
      reply = "#{base}/events/#{event.id}/participants/#{participant.id}/reply"
      answers = "#{base}/polls/#{poll.id}/participants/#{poll_participant.id}/answers"

      assert status(conn, :post, reply, %{"reply" => "decline"}) == 403
      assert status(conn, :get, answers) == 403
      yes = %{"answers" => %{to_string(option.id) => "yes"}}
      assert status(conn, :post, answers, yes) == 403

      assert Events.get_event_participant(event, participant.id).state == before_state
      assert Keila.Polls.answers_of(poll_participant) == before_answers
    end

    test "a member who helps still records attendance", context do
      as(:helper, context)
      %{conn: conn, project: project, event: event, participant: participant} = context
      path = "/projects/#{project.id}/events/#{event.id}/attendance/#{participant.id}"

      assert status(conn, :post, path, %{"attendance" => "present"}) == 302
    end

    test "a member who edits may enter them", context do
      as(:editor, context)
      %{conn: conn, project: project, event: event, participant: participant} = context
      %{poll: poll, poll_participant: poll_participant} = context

      base = "/projects/#{project.id}"
      reply = "#{base}/events/#{event.id}/participants/#{participant.id}/reply"
      answers = "#{base}/polls/#{poll.id}/participants/#{poll_participant.id}/answers"

      assert status(conn, :post, reply, %{"reply" => "decline"}) != 403
      assert status(conn, :get, answers) != 403
    end
  end

  describe "what a change sends at once" do
    test "a reply that moves up the waiting list is not for an editor", context do
      %{conn: conn, project: project, event: event} = context

      {:ok, event} =
        Events.update_event(event, %{"capacity" => 1, "waitlist_enabled" => true}, :system)

      contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
      {:ok, _} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
      {:ok, _} = Events.send_invitations(event, :system)
      event = Events.get_event(event.id)
      [first, second] = Events.get_event_participants(event)
      {:ok, _} = Events.reply(first, :accept)
      {:ok, %{state: :waitlisted}} = Events.reply(second, :accept)
      as(:editor, context)

      path = "/projects/#{project.id}/events/#{event.id}/participants/#{first.id}/reply"
      assert status(conn, :post, path, %{"reply" => "decline"}) == 403

      :ok = Roles.set_role(project, context.user.id, :responsible)
      assert status(conn, :post, path, %{"reply" => "decline"}) == 302
    end

    test "a layout of a form email counts as in use, however its ID is written", context do
      %{project: project} = context
      template = insert!(:template, project_id: project.id)
      {:ok, number} = Keila.Templates.Template.Id.decode(to_string(template.id))

      old =
        "tpl_" <> Hashids.encode(Keila.Id.deprecated_hashid_config(), number)

      {:ok, form} = Keila.Contacts.create_empty_form(project.id)

      form
      |> Ecto.Changeset.change()
      |> Ecto.Changeset.put_embed(
        :settings,
        Ecto.Changeset.change(form.settings, welcome_enabled: true)
      )
      |> Ecto.Changeset.put_embed(:welcome_email, %Keila.Mailings.Email{
        template_id: template.id
      })
      |> Keila.Repo.update!()

      for id <- [to_string(template.id), old] do
        assert KeilaWeb.EventletterPermissions.template_in_use?(project.id, id)
      end
    end

    test "only a responsible member deletes a poll", %{conn: conn, project: project} = context do
      {:ok, poll} =
        Keila.Polls.create_poll(project.id, %{
          "title" => "Meeting",
          "time_zone" => "Etc/UTC",
          "options" => [%{"starts_at" => ~U[2099-03-02 18:00:00Z]}]
        })

      {:ok, poll} = Keila.Polls.open_poll(poll)
      {:ok, poll} = Keila.Polls.close_poll(poll)
      page = "/projects/#{project.id}/polls/#{poll.id}"

      for role <- Roles.roles() -- [:responsible] do
        as(role, context)
        refute conn |> get(page) |> Map.get(:resp_body) =~ ~s(data-test="poll-delete")
        assert status(conn, :delete, page) in [403, 404]
        assert Keila.Polls.get_poll(poll.id)
      end

      :ok = Roles.set_role(project, context.user.id, :responsible)
      assert conn |> get(page) |> html_response(200) =~ ~s(data-test="poll-delete")
      assert status(conn, :delete, page) == 302
      refute Keila.Polls.get_poll(poll.id)
    end

    test "a layout of an open poll counts as in use", %{project: project} do
      template = insert!(:template, project_id: project.id)
      id = to_string(template.id)
      refute KeilaWeb.EventletterPermissions.template_in_use?(project.id, id)

      {:ok, poll} =
        Keila.Polls.create_poll(project.id, %{
          "kind" => "helpers",
          "title" => "Summer party",
          "options" => [
            %{"label" => "Cake", "starts_at" => "2030-06-01T14:00:00Z", "capacity" => "3"}
          ]
        })

      Ecto.Changeset.change(poll, template_id: template.id, state: :open) |> Keila.Repo.update!()

      assert KeilaWeb.EventletterPermissions.template_in_use?(project.id, id)
      refute KeilaWeb.EventletterPermissions.template_in_use?(project.id, "nothing")
    end
  end

  describe "drafts that become templates" do
    @from_drafts "/content-templates/from-drafts"

    test "are deleted afterwards only by a responsible member", context do
      %{conn: conn, project: project, draft: draft} = context
      path = "/projects/#{project.id}#{@from_drafts}"
      params = %{"campaign_ids" => [to_string(draft.id)], "delete" => "true"}

      as(:editor, context)
      assert status(conn, :post, path, params) == 302
      assert Keila.Mailings.get_campaign(draft.id)

      :ok = Roles.set_role(project, context.user.id, :responsible)
      assert status(conn, :post, path, params) == 302
      refute Keila.Mailings.get_campaign(draft.id)
    end
  end

  describe "the file library" do
    setup %{project: project} do
      {:ok, file} =
        Keila.Files.store_file(project.id, "assets/static/images/pixel.gif",
          filename: "pixel.gif",
          type: "image/gif"
        )

      {:ok, stored: file}
    end

    defp delete_file(%{project: project, user: user, stored: file}) do
      {:ok, session} = Keila.Auth.create_token(%{user_id: user.id, scope: "web.session"})

      socket = %Phoenix.LiveView.Socket{
        assigns: %{
          __changed__: %{},
          current_user_id: user.id,
          current_project_id: project.id,
          live_auth: %{
            token: session.key,
            user_id: user.id,
            project_id: project.id,
            permission: :edit
          },
          page: 0
        }
      }

      KeilaWeb.FileManagerLiveComponent.handle_event(
        "delete_upload",
        %{"id" => file.uuid},
        socket
      )
    end

    test "keeps its files when somebody who only edits deletes", context do
      as(:editor, context)
      delete_file(context)

      assert Keila.Files.get_file(context.stored.uuid)
    end

    test "lets a responsible member delete", context do
      delete_file(context)

      refute Keila.Files.get_file(context.stored.uuid)
    end
  end

  describe "the files of an event template" do
    setup %{project: project} do
      {:ok, template} =
        Keila.ContentTemplates.EventTemplates.create(project.id, %{"name" => "Meeting"})

      {:ok, template: template}
    end

    defp file_path(%{conn: conn, project: project, template: template}),
      do:
        KeilaWeb.Router.Helpers.event_template_path(
          conn,
          :delete_file,
          project.id,
          template.id,
          Ecto.UUID.generate()
        )

    test "are deleted by responsible members only", context do
      assert status(context.conn, :delete, file_path(context)) == 302

      as(:editor, context)
      assert status(context.conn, :delete, file_path(context)) == 403
    end
  end

  describe "every route inside a project" do
    test "is closed to the other roles unless it is listed" do
      routes =
        for route <- KeilaWeb.Router.__routes__(),
            String.starts_with?(route.path, "/projects/:project_id"),
            do: {route.plug, route.plug_opts}

      permission = fn {controller, action} ->
        KeilaWeb.EventletterPermissions.required(controller, action)
      end

      assert permission.({KeilaWeb.ContactController, :export}) == :manage
      assert permission.({KeilaWeb.SomeNewController, :index}) == :manage

      # Every route that changes something and is open to editors is a draft
      # step. Sending must never be among them.
      for {controller, action} = route <- routes,
          action in [:send_invitations, :send_updates, :send_message, :remind_now, :post_delete] do
        assert permission.(route) == :manage, "#{inspect(controller)} #{action}"
      end
    end
  end

  describe "the members tab" do
    test "lists members and changes a role", %{conn: conn, project: project} do
      other = insert!(:activated_user)
      :ok = Roles.add_member(project, other.email, :reader)
      path = "/projects/#{project.id}/settings/members"

      assert conn |> get(path) |> html_response(200) =~ other.email

      conn = put(conn, path, %{"user_id" => to_string(other.id), "role" => "helper"})

      assert redirected_to(conn) == path
      assert Roles.role(project.id, other.id) == :helper
    end

    test "keeps the last responsible member", %{conn: conn, project: project, user: user} do
      path = "/projects/#{project.id}/settings/members"

      for params <- [
            %{"user_id" => to_string(user.id), "role" => "reader"},
            %{"remove_user_id" => to_string(user.id)}
          ] do
        conn = put(conn, path, params)

        assert redirected_to(conn) == path
        assert Phoenix.Flash.get(conn.assigns.flash, :error)
      end

      assert Roles.role(project.id, user.id) == :responsible
      assert Keila.Projects.get_user_project(user.id, project.id)
    end

    test "changes nothing for somebody of another project", %{conn: conn, project: project} do
      stranger = insert!(:activated_user)
      {:ok, other} = Keila.Projects.create_project(stranger.id, %{"name" => "Other"})
      path = "/projects/#{project.id}/settings/members"

      conn = put(conn, path, %{"user_id" => to_string(stranger.id), "role" => "reader"})

      assert Phoenix.Flash.get(conn.assigns.flash, :error)
      assert Roles.role(project.id, stranger.id) == :responsible
      assert Roles.role(other.id, stranger.id) == :responsible
      assert Keila.Repo.all(Keila.Roles.ProjectRole) == []
    end

    test "lets only administrators add members", %{conn: conn, project: project} do
      other = insert!(:activated_user)
      path = "/projects/#{project.id}/settings/members"

      put(conn, path, %{"member" => %{"email" => other.email, "role" => "editor"}})

      assert Keila.Projects.get_user_project(other.id, project.id) == nil
    end
  end
end
