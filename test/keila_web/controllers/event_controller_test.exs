defmodule KeilaWeb.EventControllerTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Events
  alias Keila.Events.Event
  @endpoint KeilaWeb.Endpoint

  defp create_event(conn, project, sender, extra \\ %{}) do
    params =
      Map.merge(
        %{
          "title" => "Comité meeting",
          "starts_at_local" => "2099-03-02T19:30",
          "ends_at_local" => "2099-03-02T21:00",
          "time_zone" => "Europe/Luxembourg",
          "location" => "Town hall",
          "reply_mode" => "opt_out",
          "sender_id" => sender.id
        },
        extra
      )

    conn = post(conn, Routes.event_path(conn, :create, project.id), %{"event" => params})
    assert "/projects/" <> _ = path = redirected_to(conn)
    id = path |> String.split("/") |> List.last()
    Events.get_project_event(project.id, id)
  end

  setup %{conn: conn} do
    {u1, u2} = with_seed()
    admin? = &Keila.Auth.has_permission?(&1.id, Keila.Auth.root_group().id, "administer_keila")
    {admin, regular} = if admin?.(u1), do: {u1, u2}, else: {u2, u1}
    refute admin?.(regular)

    {conn, project} = with_login_and_project(conn, user: regular)
    sender = insert!(:mailings_sender, project_id: project.id)
    %{conn: conn, project: project, sender: sender, admin: admin, regular: regular}
  end

  @tag timeout: 300_000
  @tag ownership_timeout: 300_000
  test "large event lists are inserted completely and only once", context do
    %{conn: conn, project: project, sender: sender} = context
    event = create_event(conn, project, sender)
    now = DateTime.utc_now(:second)

    ids =
      build_n(:contact, 9_000, fn _ -> %{project_id: project.id} end)
      |> Enum.map(&Map.take(&1, [:project_id, :email, :first_name, :last_name, :status]))
      |> Enum.map(&Map.merge(&1, %{updated_at: now, inserted_at: now}))
      |> Enum.chunk_every(1_000)
      |> Enum.flat_map(fn rows ->
        {_, records} = Keila.Repo.insert_all(Keila.Contacts.Contact, rows, returning: [:id])
        Enum.map(records, & &1.id)
      end)

    assert {:ok, 9_000} = Events.add_participants(event, ids, :system)
    assert {:ok, 0} = Events.add_participants(event, ids, :system)
  end

  test "index and menu entry", %{conn: conn, project: project} do
    conn = get(conn, Routes.event_path(conn, :index, project.id))
    body = html_response(conn, 200)
    assert body =~ "Events"
    assert body =~ "Create event"
  end

  test "the form stores the online meeting and the event page links it", context do
    %{conn: conn, project: project, sender: sender} = context
    url = "https://meet.example.org/board"
    event = create_event(conn, project, sender, %{"online_meeting_url" => url})
    assert event.online_meeting_url == url

    body = html_response(get(conn, Routes.event_path(conn, :show, project.id, event.id)), 200)
    assert body =~ ~s(href="#{url}" rel="noreferrer noopener")

    conn =
      put(conn, Routes.event_path(conn, :update, project.id, event.id), %{
        "event" => %{"online_meeting_url" => "http://meet.example.org/board"}
      })

    body = response(conn, 200)
    assert body =~ "must be a complete link that starts with https://"
    assert body =~ ~s(value="http://meet.example.org/board")
    assert body =~ ~s(aria-invalid="true")
    assert Events.get_event(event.id).online_meeting_url == url
  end

  test "event links and combined segment labels survive storage", context do
    %{conn: conn, project: project, sender: sender} = context
    url = "https://example.org/" <> String.duplicate("x", 280)
    event = create_event(conn, project, sender, %{"external_url" => url})
    assert event.external_url == url

    source = String.duplicate("a", 130) <> ", " <> String.duplicate("b", 130)
    contact = insert!(:contact, project_id: project.id)
    assert {:ok, 1} = Events.add_participants(event, [contact.id], :system, source: source)

    assert %{old_state: ^source} =
             Keila.Repo.get_by!(Keila.Events.AuditEntry,
               event_id: event.id,
               action: "participants_added"
             )
  end

  test "creating an event converts local times to UTC", %{
    conn: conn,
    project: project,
    sender: sender
  } do
    event = create_event(conn, project, sender)
    # 19:30 in Luxembourg in March (CET, UTC+1) is 18:30 UTC
    assert event.starts_at == ~U[2099-03-02 18:30:00Z]
    assert event.reply_mode == :opt_out

    body = html_response(get(conn, Routes.event_path(conn, :show, project.id, event.id)), 200)
    assert body =~ "Comité meeting"
    assert body =~ "02.03.2099, 19:30 – 21:00"
  end

  test "editing preserves a time zone outside the short list", context do
    %{conn: conn, project: project, sender: sender} = context
    event = create_event(conn, project, sender, %{"time_zone" => "Asia/Tokyo"})

    page =
      conn
      |> get(Routes.event_path(conn, :edit, project.id, event.id))
      |> html_response(200)
      |> Floki.parse_document!()

    value = fn selector -> page |> Floki.find(selector) |> Floki.attribute("value") |> hd() end
    zone = value.("#event-form_time_zone option[selected]")
    assert zone == "Asia/Tokyo"

    params = %{
      "time_zone" => zone,
      "starts_at_local" => value.(~s([name="event[starts_at_local]"])),
      "ends_at_local" => value.(~s([name="event[ends_at_local]"]))
    }

    path = Routes.event_path(conn, :update, project.id, event.id)
    assert redirected_to(put(conn, path, %{"event" => params}))
    updated = Events.get_event(event.id)
    assert updated.time_zone == event.time_zone
    assert updated.starts_at == event.starts_at
    assert updated.ends_at == event.ends_at
  end

  test "the date fields have labels and name their errors", context do
    %{conn: conn, project: project} = context

    params = %{
      "title" => "Meeting",
      "starts_at_local" => "2099-03-02T19:30",
      "ends_at_local" => "2099-03-02T18:00",
      "time_zone" => "Europe/Luxembourg",
      "reply_mode" => "opt_out"
    }

    new = conn |> get(Routes.event_path(conn, :new, project.id)) |> html_response(200)
    failed = conn |> post(Routes.event_path(conn, :create, project.id), %{"event" => params})

    for html <- [new, html_response(failed, 200)],
        field <- ~w[starts_at ends_at reply_deadline change_deadline] do
      document = Floki.parse_document!(html)
      assert [_] = Floki.find(document, "label[for='event_#{field}_local']")
      assert [_] = Floki.find(document, "input#event_#{field}_local")
    end

    document = failed.resp_body |> Floki.parse_document!()

    assert Floki.attribute(document, "#event_ends_at_local", "aria-describedby") ==
             ["event_ends_at_errors"]

    assert [_] = Floki.find(document, "#event_ends_at_errors")
    assert Floki.attribute(document, "#event_starts_at_local", "aria-describedby") == []
  end

  test "invalid input renders the form with errors", %{conn: conn, project: project} do
    conn =
      post(conn, Routes.event_path(conn, :create, project.id), %{"event" => %{"title" => ""}})

    assert html_response(conn, 200) =~ "New event"
  end

  test "invite, send and reply on behalf of a participant", %{
    conn: conn,
    project: project,
    sender: sender
  } do
    event = create_event(conn, project, sender, %{"reply_mode" => "opt_in"})
    member = insert!(:contact, project_id: project.id, data: %{"groupes" => ["comite"]})
    _other = insert!(:contact, project_id: project.id)

    segment =
      insert!(:contacts_segment, project_id: project.id, filter: %{"data.groupes" => "comite"})

    body =
      conn
      |> post(Routes.event_path(conn, :preview_invite, project.id, event.id), %{
        "segment_ids" => [segment.id]
      })
      |> html_response(200)

    assert body =~ member.email
    assert body =~ "1 contact will be added"

    conn2 =
      post(conn, Routes.event_path(conn, :add_participants, project.id, event.id), %{
        "contact_ids" => [member.id]
      })

    assert redirected_to(conn2) =~ event.id

    conn3 = post(conn, Routes.event_path(conn, :send_invitations, project.id, event.id))
    assert redirected_to(conn3) =~ event.id
    assert Keila.Repo.get!(Event, event.id).state == :published
    assert_enqueued(worker: Keila.Events.NotificationWorker)

    [p] = Events.get_event_participants(event)

    post(conn, Routes.event_path(conn, :reply, project.id, event.id, p.id), %{"reply" => "accept"})

    p = Events.get_participant(p.id)
    assert p.state == :accepted
    assert p.replied_by == :organiser
  end

  test "export is limited to instance admins", %{conn: conn, project: project, sender: sender} do
    event = create_event(conn, project, sender)
    contact = insert!(:contact, project_id: project.id)
    {:ok, _} = Events.add_participants(event, [contact.id], :system)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.event_path(conn, :export, project.id, event.id))
    end
  end

  test "export works for admins", %{admin: admin} do
    Keila.ExportHelpers.instance_exports("full")
    {conn, project} = with_login_and_project(build_conn(), user: admin)
    sender = insert!(:mailings_sender, project_id: project.id)
    event = create_event(conn, project, sender)
    contact = insert!(:contact, project_id: project.id)
    {:ok, _} = Events.add_participants(event, [contact.id], :system)

    path = Routes.event_path(conn, :export, project.id, event.id)

    # A list without a purpose is refused.
    assert redirected_to(get(conn, path)) =~ event.id

    conn = get(conn, path, %{"purpose" => "attendance"})
    assert response(conn, 200) =~ contact.email

    assert [%{subject: "event_participants", purpose: "attendance"}] =
             Keila.Exports.list_log(project.id)

    xlsx = get(conn, path, %{"purpose" => "proof", "format" => "xlsx"})
    assert <<"PK", _::binary>> = response(xlsx, 200)

    assert ["attendance", "proof"] ==
             project.id |> Keila.Exports.list_log() |> Enum.map(& &1.purpose) |> Enum.sort()
  end

  test "no participant list while the instance allows numbers only", %{admin: admin} do
    {conn, project} = with_login_and_project(build_conn(), user: admin)
    sender = insert!(:mailings_sender, project_id: project.id)
    event = create_event(conn, project, sender)

    path = Routes.event_path(conn, :export, project.id, event.id)
    conn = get(conn, path, %{"purpose" => "attendance"})

    assert redirected_to(conn) =~ event.id
    assert Keila.Exports.list_log(project.id) == []
  end

  test "cancel with notification", %{conn: conn, project: project, sender: sender} do
    event = create_event(conn, project, sender)
    contact = insert!(:contact, project_id: project.id)
    {:ok, _} = Events.add_participants(event, [contact.id], :system)
    {:ok, _} = Events.send_invitations(event, :system)

    assert html_response(get(conn, Routes.event_path(conn, :cancel, project.id, event.id)), 200) =~
             "Cancel event?"

    post(conn, Routes.event_path(conn, :post_cancel, project.id, event.id), %{"notify" => "true"})
    assert Keila.Repo.get!(Event, event.id).state == :cancelled
  end

  test "events of other projects are not accessible", %{
    conn: conn,
    project: project,
    sender: sender,
    admin: admin
  } do
    event = create_event(conn, project, sender)
    {conn2, project2} = with_login_and_project(build_conn(), user: admin)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn2, Routes.event_path(conn2, :show, project2.id, event.id))
    end
  end

  test "attendance list: mark, clear and print", %{conn: conn, project: project, sender: sender} do
    event = create_event(conn, project, sender)
    contact = insert!(:contact, project_id: project.id, first_name: "Lisa", last_name: "Kremer")
    {:ok, _} = Events.add_participants(event, [contact.id], :system)
    [p] = Events.get_event_participants(event)

    body = html_response(get(conn, Routes.event_path(conn, :show, project.id, event.id)), 200)
    assert body =~ Routes.event_path(conn, :attendance, project.id, event.id)

    body =
      html_response(get(conn, Routes.event_path(conn, :attendance, project.id, event.id)), 200)

    assert body =~ "Lisa Kremer"
    assert body =~ "Not marked"

    path = Routes.event_path(conn, :set_attendance, project.id, event.id, p.id)
    conn2 = post(conn, path, %{"attendance" => "present"})
    assert redirected_to(conn2) =~ "/attendance#p-#{p.id}"
    assert Events.get_participant(p.id).attendance == :present

    conn2 = post(conn, path, %{"attendance" => "clear"})
    assert redirected_to(conn2) =~ "/attendance"
    assert Events.get_participant(p.id).attendance == nil

    conn2 = post(conn, path, %{"attendance" => "nonsense"})
    assert Phoenix.Flash.get(conn2.assigns.flash, :error) =~ "could not be saved"
    assert Events.get_participant(p.id).attendance == nil

    {:ok, _} = Events.set_attendance(p, :excused, {:user, "x"})

    body =
      html_response(
        get(conn, Routes.event_path(conn, :attendance_print, project.id, event.id)),
        200
      )

    assert body =~ "Lisa Kremer"
    assert body =~ "<table"
    refute body =~ "<nav"
  end

  test "attendance of other events and projects cannot be changed", %{
    conn: conn,
    project: project,
    sender: sender,
    admin: admin
  } do
    event = create_event(conn, project, sender)
    other_event = create_event(conn, project, sender)
    contact = insert!(:contact, project_id: project.id)
    {:ok, _} = Events.add_participants(other_event, [contact.id], :system)
    [p] = Events.get_event_participants(other_event)

    conn2 =
      post(conn, Routes.event_path(conn, :set_attendance, project.id, event.id, p.id), %{
        "attendance" => "present"
      })

    assert Phoenix.Flash.get(conn2.assigns.flash, :error) =~ "could not be saved"
    assert Events.get_participant(p.id).attendance == nil

    {conn3, project3} = with_login_and_project(build_conn(), user: admin)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn3, Routes.event_path(conn3, :attendance, project3.id, event.id))
    end

    assert_raise KeilaWeb.NotFoundError, fn ->
      post(conn3, Routes.event_path(conn3, :set_attendance, project3.id, event.id, p.id), %{
        "attendance" => "present"
      })
    end
  end

  test "event types", %{conn: conn, project: project} do
    conn2 =
      post(conn, Routes.event_type_path(conn, :create, project.id), %{
        "event_type" => %{"name" => "Comité", "reply_mode" => "opt_out"}
      })

    assert redirected_to(conn2) == Routes.event_type_path(conn, :index, project.id)
    [type] = Events.get_project_types(project.id)

    body =
      html_response(get(conn, Routes.event_path(conn, :new, project.id, type_id: type.id)), 200)

    assert body =~ "New event"
  end

  test "uploading, downloading and removing a PDF", %{
    conn: conn,
    project: project,
    sender: sender
  } do
    event = create_event(conn, project, sender, %{"access_code" => "8813"})
    path = Path.join(System.tmp_dir!(), "upload-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "%PDF-1.4 agenda")
    on_exit(fn -> File.rm(path) end)

    upload = %Plug.Upload{path: path, filename: "agenda.pdf", content_type: "application/pdf"}

    conn =
      post(conn, Routes.event_path(conn, :add_attachment, project.id, event.id), %{
        "attachment" => upload
      })

    assert redirected_to(conn) ==
             Routes.event_path(conn, :show, project.id, event.id, tab: :files)

    assert [attachment] = Events.get_event_attachments(event)

    body = html_response(get(conn, Routes.event_path(conn, :show, project.id, event.id)), 200)
    assert body =~ "agenda.pdf"
    assert body =~ "8813"

    conn =
      get(conn, Routes.event_path(conn, :attachment, project.id, event.id, attachment.id))

    assert response(conn, 200) == "%PDF-1.4 agenda"

    conn =
      delete(
        conn,
        Routes.event_path(conn, :delete_attachment, project.id, event.id, attachment.id)
      )

    assert redirected_to(conn)
    assert [] == Events.get_event_attachments(event)
  end

  test "uploading something that is not a PDF fails", %{
    conn: conn,
    project: project,
    sender: sender
  } do
    event = create_event(conn, project, sender)
    path = Path.join(System.tmp_dir!(), "upload-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "not a pdf")
    on_exit(fn -> File.rm(path) end)

    upload = %Plug.Upload{path: path, filename: "agenda.pdf", content_type: "application/pdf"}

    conn =
      post(conn, Routes.event_path(conn, :add_attachment, project.id, event.id), %{
        "attachment" => upload
      })

    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Only PDF files"
    assert [] == Events.get_event_attachments(event)
  end

  test "deadlines as days before the start", %{conn: conn, project: project, sender: sender} do
    event =
      create_event(conn, project, sender, %{
        "reply_deadline_local" => "",
        "reply_deadline_days" => "3",
        "change_deadline_local" => "2099-03-01T12:00",
        "change_deadline_days" => "5"
      })

    # 2 March 19:30 in Luxembourg (UTC+1), three days earlier
    assert event.reply_deadline == ~U[2099-02-27 18:30:00Z]
    # A date wins over days
    assert event.change_deadline == ~U[2099-03-01 11:00:00Z]

    html = conn |> get(Routes.event_path(conn, :show, project.id, event.id)) |> html_response(200)
    assert html =~ "(3 days before)"

    html = conn |> get(Routes.event_path(conn, :edit, project.id, event.id)) |> html_response(200)
    assert html =~ ~s(name="event[reply_deadline_days]")
    assert html =~ ~s(value="3")
  end

  test "reminders on events and event types", %{conn: conn, project: project, sender: sender} do
    {:ok, type} = Events.create_type(project.id, %{"name" => "Meeting", "reply_mode" => "opt_in"})

    conn =
      post(conn, Routes.event_type_path(conn, :add_reminder, project.id, type.id), %{
        "reminder" => %{"kind" => "before_event", "offset_hours" => "72"}
      })

    assert redirected_to(conn) =~ "#reminders"

    html =
      conn
      |> get(Routes.event_type_path(conn, :edit, project.id, type.id))
      |> html_response(200)

    assert html =~ "72 hours before the start"

    event = create_event(conn, project, sender, %{"type_id" => type.id})
    assert [rule] = Events.Reminders.list_rules(event)

    html =
      conn
      |> get(Routes.event_path(conn, :show, project.id, event.id, tab: :messages))
      |> html_response(200)

    assert html =~ "72 hours before the start"
    assert html =~ "currently 0 recipients"

    conn =
      post(conn, Routes.event_path(conn, :toggle_reminder, project.id, event.id, rule.id), %{
        "enabled" => "false"
      })

    assert [%{enabled: false}] = Events.Reminders.list_rules(event)

    conn =
      post(conn, Routes.event_path(conn, :add_reminder, project.id, event.id), %{
        "reminder" => %{"kind" => "before_event", "offset_hours" => "0"}
      })

    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "could not be added"

    conn = delete(conn, Routes.event_path(conn, :delete_reminder, project.id, event.id, rule.id))
    assert redirected_to(conn) =~ "tab=messages"
    assert [] == Events.Reminders.list_rules(event)
  end
end
