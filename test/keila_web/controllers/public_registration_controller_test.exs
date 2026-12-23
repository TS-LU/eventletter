defmodule KeilaWeb.PublicRegistrationControllerTest do
  use KeilaWeb.ConnCase, async: false
  import KeilaWeb.RateLimitHelpers
  use Oban.Testing, repo: Keila.Repo

  import Ecto.Query
  alias Keila.Repo

  alias Keila.Events
  alias Keila.Events.{Notification, Registration, Registrations}

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, %{"name" => "Club"})
    sender = insert!(:mailings_sender, project_id: project.id)

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Open day",
        "starts_at" => "2030-06-01T10:00:00Z",
        "sender_id" => sender.id,
        "visibility" => "public",
        "capacity" => "1",
        "max_guests" => "1",
        "language" => "en"
      })

    Keila.EventsTestHelper.privacy_ready!(project)
    {:ok, event} = Events.open_registration(event, :system)

    %{user: user, project: project, event: event}
  end

  @ada %{"first_name" => "Ada", "last_name" => "Baker", "email" => " Ada@Example.org "}

  defp register(conn, event, params, extra \\ %{}),
    do:
      post(
        conn,
        Routes.public_registration_path(build_conn(), :new, event.public_key),
        Map.merge(%{"registration" => params}, extra)
      )

  defp token_from_email do
    message = Repo.one!(from(m in Keila.Mailings.Message))
    [_, token] = Regex.run(~r{/e/confirm/([\w-]+)}, message.text_body)
    token
  end

  defp contacts(project),
    do: Repo.all(from(c in Keila.Contacts.Contact, where: c.project_id == ^project.id))

  test "a maximum length title fits both registration mail and group", context do
    %{conn: conn, project: project, event: event} = context
    title = String.duplicate("a", 255)
    {:ok, event} = Events.update_event(event, %{"title" => title}, :system)
    assert conn |> register(event, @ada) |> html_response(200)

    result =
      post(conn, Routes.public_registration_path(build_conn(), :confirm, token_from_email()))

    assert redirected_to(result) == Routes.public_event_path(build_conn(), :show, event.id)
    assert [_] = contacts(project)
    assert [_] = Keila.Contacts.get_project_segments(project.id)
    assert Events.get_event(event.id).title == title
  end

  test "the email before the confirmation does not name the online meeting", context do
    %{conn: conn, event: event} = context
    url = "https://meet.example.org/open-day"
    {:ok, _} = Events.update_event(event, %{"online_meeting_url" => url}, :system)

    page =
      conn
      |> get(Routes.public_registration_path(build_conn(), :new, event.public_key))
      |> html_response(200)

    assert page =~ "Everyone who has a place gets the link by email."
    refute page =~ "meet.example.org"

    assert conn |> register(event, @ada) |> html_response(200)
    message = Repo.one!(from(m in Keila.Mailings.Message))
    refute message.text_body =~ "meet.example.org"
    refute message.html_body =~ "meet.example.org"
  end

  test "registers only after the click on the confirmation page", context do
    %{conn: conn, project: project, event: event} = context

    assert conn
           |> get(Routes.public_registration_path(build_conn(), :new, event.public_key))
           |> html_response(200) =~ "Open day"

    assert conn |> register(event, @ada) |> html_response(200) =~ "Check your email"
    assert contacts(project) == []

    token = token_from_email()

    assert conn
           |> get(Routes.public_registration_path(build_conn(), :confirm, token))
           |> html_response(200) =~ "ada@example.org"

    assert contacts(project) == []

    conn = post(conn, Routes.public_registration_path(build_conn(), :confirm, token))
    assert redirected_to(conn) == Routes.public_event_path(build_conn(), :show, event.id)

    assert [%{email: "ada@example.org", first_name: "Ada"}] = contacts(project)
    assert %{expected: 1} = Events.counts(event)
    assert Repo.all(Registration) == []
    assert Repo.get_by(Notification, event_id: event.id, kind: :confirmation)

    assert conn
           |> recycle()
           |> get(Routes.public_event_path(build_conn(), :show, event.id))
           |> html_response(200) =~ "Open day"

    assert build_conn()
           |> post(Routes.public_registration_path(build_conn(), :confirm, token))
           |> html_response(404)
  end

  test "keeps the data of a known contact", %{conn: conn, project: project, event: event} do
    insert!(:contact, project_id: project.id, email: "ada@example.org", first_name: "Countess")

    register(conn, event, @ada)
    post(conn, Routes.public_registration_path(build_conn(), :confirm, token_from_email()))

    assert [%{first_name: "Countess"}] = contacts(project)
  end

  test "a confirmed registration gets a cancellation without an invitation run", context do
    %{conn: conn, project: project, event: event} = context
    register(conn, event, @ada)
    path = Routes.public_registration_path(build_conn(), :confirm, token_from_email())
    assert conn |> post(path) |> redirected_to()
    refute Events.get_event(event.id).invitations_sent_at
    confirmation = Repo.get_by!(Notification, event_id: event.id, kind: :confirmation)

    other = insert!(:contact, project_id: project.id)
    {:ok, 1} = Events.add_participants(event, [other.id], :system)
    assert {:ok, _} = Events.cancel_event(event, :system, notify: true)

    assert [notice] =
             Repo.all(
               from n in Notification, where: n.event_id == ^event.id and n.kind == :cancellation
             )

    assert notice.participant_id == confirmation.participant_id
  end

  test "an unavailable sender does not count as a sent confirmation", %{event: event} do
    sender = insert!(:mailings_sender, project_id: event.project_id)
    Repo.delete!(sender)
    stale = %{event | sender_id: sender.id}

    assert :ok = Registrations.request(stale, @ada)
    refute Repo.exists?(Registration)
    refute Repo.exists?(Keila.Events.RegistrationSend)
    refute Repo.exists?(Keila.Mailings.Message)

    assert :ok = Registrations.request(event, @ada)
    assert Repo.aggregate(Keila.Mailings.Message, :count) == 1
  end

  test "sends one email per address and hour, without saying so", context do
    %{conn: conn, event: event} = context

    for _ <- 1..3 do
      assert conn |> register(event, @ada) |> html_response(200) =~ "Check your email"
    end

    assert Repo.aggregate(Keila.Mailings.Message, :count) == 1
  end

  test "puts nothing the visitor typed into the email", %{conn: conn, event: event} do
    register(conn, event, %{@ada | "first_name" => "win.example.com"})

    message = Repo.one!(Keila.Mailings.Message)
    refute message.text_body =~ "win.example.com"
    refute message.html_body =~ "win.example.com"
  end

  test "ignores forms with the hidden field filled in", %{conn: conn, event: event} do
    register(conn, event, @ada, %{"website" => "https://example.org"})

    assert Repo.all(Registration) == []
  end

  test "validate names against the contact limits before delivery", %{conn: conn, event: event} do
    for field <- ["first_name", "last_name"] do
      params = Map.put(@ada, field, String.duplicate("A", 51))
      assert conn |> register(event, params) |> html_response(422)
    end

    assert Repo.aggregate(Keila.Mailings.Message, :count) == 0
    assert Repo.all(Registration) == []
    params = Map.put(@ada, "first_name", String.duplicate("A", 50))
    assert conn |> register(event, params) |> html_response(200)
    path = Routes.public_registration_path(build_conn(), :confirm, token_from_email())
    assert conn |> post(path) |> redirected_to()
  end

  test "refuses names with links", %{conn: conn, event: event} do
    params = %{@ada | "first_name" => "See http://example.org"}

    assert conn |> register(event, params) |> html_response(422) =~ "check your name"
    assert Repo.all(Registration) == []
  end

  test "says when the places are gone", %{conn: conn, event: event} do
    register(conn, event, @ada)
    first = token_from_email()
    Repo.delete_all(Keila.Mailings.Message)
    register(conn, event, %{@ada | "email" => "cleo@example.org"})
    second = token_from_email()

    assert conn
           |> post(Routes.public_registration_path(build_conn(), :confirm, first))
           |> redirected_to()

    assert build_conn()
           |> post(Routes.public_registration_path(build_conn(), :confirm, second))
           |> html_response(422) =~ "All places"

    assert conn
           |> get(Routes.public_registration_path(build_conn(), :new, event.public_key))
           |> html_response(200) =~ "All places"
  end

  test "a validation error keeps the selected guest count", %{conn: conn, event: event} do
    params = Map.merge(@ada, %{"first_name" => "", "guest_count" => "1"})

    selected =
      conn
      |> register(event, params)
      |> html_response(422)
      |> Floki.parse_document!()
      |> Floki.find("select[name='registration[guest_count]'] option[selected]")
      |> Floki.attribute("value")

    assert selected == ["1"]
  end

  test "is closed for events that are not public", %{conn: conn, event: event} do
    Repo.update!(Ecto.Changeset.change(event, visibility: :invited))

    assert conn
           |> get(Routes.public_registration_path(build_conn(), :new, event.public_key))
           |> html_response(404)

    refute Registrations.open?(Events.get_event(event.id))
  end

  defp confirm_path(token), do: Routes.public_registration_path(build_conn(), :confirm, token)

  test "refuses an expired link and a link used before", %{conn: conn, event: event} do
    register(conn, event, @ada)
    token = token_from_email()

    Repo.update_all(Registration, set: [expires_at: ~U[2020-01-01 00:00:00Z]])
    assert conn |> get(confirm_path(token)) |> html_response(404)
    assert build_conn() |> post(confirm_path(token)) |> html_response(404)

    Repo.update_all(Registration, set: [expires_at: ~U[2099-01-01 00:00:00Z]])
    assert build_conn() |> post(confirm_path(token)) |> redirected_to()
    assert build_conn() |> post(confirm_path(token)) |> html_response(404)
  end

  test "marks a new contact and leaves it out of emails to all contacts", context do
    %{conn: conn, project: project, event: event} = context
    insert!(:contact, project_id: project.id, email: "member@example.org")
    register(conn, event, @ada)
    post(conn, confirm_path(token_from_email()))

    reach = fn segment ->
      filter = %{"$and" => [Registrations.audience_filter(segment), %{"status" => "active"}]}

      project.id
      |> Keila.Contacts.get_project_contacts(filter: filter)
      |> Enum.map(& &1.email)
    end

    assert reach.(nil) == ["member@example.org"]

    assert [%{name: "Registration Open day"} = group] =
             Keila.Contacts.get_project_segments(project.id)

    assert reach.(group) == ["ada@example.org"]
  end

  test "puts a contact from registration into the group of each event", context do
    %{conn: conn, project: project, event: event} = context
    register(conn, event, @ada)
    post(conn, confirm_path(token_from_email()))
    Repo.delete_all(Keila.Mailings.Message)

    {:ok, other} =
      Events.create_event(project.id, %{
        "title" => "Course",
        "starts_at" => "2099-07-01T10:00:00Z",
        "sender_id" => event.sender_id,
        "visibility" => "public"
      })

    {:ok, other} = Events.open_registration(other, :system)
    register(build_conn(), other, @ada)
    post(build_conn(), confirm_path(token_from_email()))

    [contact] = contacts(project)
    assert contact.data["registrations"] == [to_string(event.id), to_string(other.id)]
    assert contact.data["registration_only"] == "yes"
    assert length(Keila.Contacts.get_project_segments(project.id)) == 2
  end

  test "says on the event page why a registration without privacy settings is closed",
       context do
    %{user: user, project: project, event: event} = context
    conn = with_login(build_conn(), user: user)
    page = Routes.event_path(build_conn(), :show, project.id, event.id)

    refute conn |> get(page) |> html_response(200) =~ ~s(id="registration-privacy-missing")

    {:ok, _} = Keila.ProjectSettings.update(project.id, %{"data_controller" => ""})

    assert conn |> get(page) |> html_response(200) =~ ~s(id="registration-privacy-missing")
  end

  test "names who is responsible for the data", %{conn: conn, project: project, event: event} do
    {:ok, _} =
      Keila.ProjectSettings.update(project.id, %{"privacy_url" => "https://example.org/privacy"})

    html =
      conn
      |> get(Routes.public_registration_path(build_conn(), :new, event.public_key))
      |> html_response(200)

    assert html =~ "Example Club"
    assert html =~ "privacy@example.org"

    page =
      conn
      |> get(Routes.public_registration_path(build_conn(), :privacy, event.public_key))
      |> html_response(200)

    assert page =~ "Example Data Protection Authority"
    assert page =~ ~s(href="https://example.org/privacy")

    assert {:error, _} =
             Keila.ProjectSettings.update(project.id, %{"privacy_url" => "javascript:alert(1)"})
  end

  test "counts sent emails per address and day, also confirmed ones", context do
    %{conn: conn, event: event} = context
    Repo.update!(Ecto.Changeset.change(event, capacity: nil))
    register(conn, event, @ada)
    post(conn, confirm_path(token_from_email()))
    assert [sent] = Repo.all(Keila.Events.RegistrationSend)

    earlier = DateTime.utc_now() |> DateTime.add(-7200) |> DateTime.truncate(:second)
    Repo.update_all(Keila.Events.RegistrationSend, set: [inserted_at: earlier])
    for _ <- 1..4, do: Repo.insert!(%{sent | id: nil, inserted_at: earlier})

    log = ExUnit.CaptureLog.capture_log(fn -> register(build_conn(), event, @ada) end)

    assert log =~ "limit for one address reached"
    assert Repo.all(Registration) == []
  end

  test "removes expired registrations and old counts", %{conn: conn, event: event} do
    register(conn, event, @ada)

    assert :ok = perform_job(Keila.Events.RegistrationPurgeWorker, %{})
    assert [_] = Repo.all(Registration)

    Registrations.purge(DateTime.add(DateTime.utc_now(), 49 * 3600))
    assert Repo.all(Registration) == []
    assert Repo.all(Keila.Events.RegistrationSend) == []
  end

  test "keeps the value derived from an address for about 24 hours, as the notice says",
       context do
    %{conn: conn, event: event} = context
    register(conn, event, @ada)
    [sent] = Repo.all(Keila.Events.RegistrationSend)

    Registrations.purge(DateTime.add(sent.inserted_at, 24 * 3600 - 1))
    assert [_] = Repo.all(Keila.Events.RegistrationSend)

    Registrations.purge(DateTime.add(sent.inserted_at, 24 * 3600))
    assert [] = Repo.all(Keila.Events.RegistrationSend)

    # The deletion runs every hour, so a value can be kept for almost 25 hours.
    {_plugin, options} =
      Enum.find(
        Application.fetch_env!(:keila, Oban)[:plugins],
        &match?({Oban.Cron, _}, &1)
      )

    assert {"7 * * * *", Keila.Events.RegistrationPurgeWorker} in options[:crontab]

    for {language, text} <- [
          {"en", "for about 24 hours. From this value alone, the address cannot be read"},
          {"de", "rund 24 Stunden lang"},
          {"fr", "pendant environ 24 heures"},
          {"lb", "ongeféier 24 Stonne laang"}
        ] do
      event |> Ecto.Changeset.change(language: language) |> Repo.update!()

      page =
        build_conn()
        |> get(Routes.public_registration_path(build_conn(), :privacy, event.public_key))
        |> html_response(200)

      assert page =~ text
    end
  end

  test "sets the right to object apart from the other rights", context do
    %{project: project, event: event} = context

    objection = fn action ->
      build_conn()
      |> get(Routes.public_registration_path(build_conn(), action, event.public_key))
      |> html_response(200)
      |> Floki.parse_document!()
      |> Floki.find("#registration-objection")
      |> Floki.text()
    end

    for action <- [:new, :privacy] do
      assert objection.(action) =~ "Your right to object"
      assert objection.(action) =~ "write to privacy@example.org."
    end

    {:ok, _} =
      Keila.ProjectSettings.update(project.id, %{
        "dpo_appointed" => "true",
        "dpo_contact" => "officer@example.org"
      })

    for action <- [:new, :privacy],
        do: assert(objection.(action) =~ "write to officer@example.org.")
  end

  test "limits the form per visitor", %{event: event} do
    post_from = fn ->
      build_conn()
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> put_req_header("x-forwarded-for", "198.51.100.77")
      |> post(Routes.public_registration_path(build_conn(), :new, event.public_key), %{
        "website" => "filled"
      })
    end

    assert_refused_after(build_conn(), 30, 200, fn _ -> post_from.() end)
  end

  test "limits the form per IPv6 network", %{event: event} do
    post_from = fn ip ->
      build_conn()
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> put_req_header("x-forwarded-for", ip)
      |> post(Routes.public_registration_path(build_conn(), :new, event.public_key), %{
        "website" => "filled"
      })
    end

    # Always another address of the same network
    assert_refused_after(build_conn(), 30, 200, fn _ ->
      post_from.("2001:db8:0:77:#{Integer.to_string(:rand.uniform(0xFFFF), 16)}::1")
    end)

    assert post_from.("2001:db8:0:78::1").status == 200
  end

  test "offers three guests when an event is opened without a number", %{project: project} do
    params = %{"title" => "Course", "starts_at" => "2030-06-01T10:00:00Z"}

    {:ok, public} =
      Events.create_event(project.id, Map.put(params, "visibility", "public"))

    {:ok, none} =
      Events.create_event(
        project.id,
        Map.merge(params, %{"visibility" => "public", "max_guests" => "0"})
      )

    {:ok, invited} = Events.create_event(project.id, params)

    assert {public.max_guests, none.max_guests, invited.max_guests} == {3, 0, 0}
  end
end
