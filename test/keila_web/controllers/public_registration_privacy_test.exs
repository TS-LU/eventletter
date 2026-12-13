defmodule KeilaWeb.PublicRegistrationPrivacyTest do
  @moduledoc """
  Privacy by default of the open registration (ADR 0032): the consent for
  special categories of data, its withdrawal, the retention period, the
  readiness of the project, who may be written to, and pages without tracking.
  """
  use KeilaWeb.ConnCase, async: false
  use Oban.Testing, repo: Keila.Repo

  import Ecto.Query
  alias Keila.Repo

  alias Keila.{Events, Privacy, ProjectSettings}
  alias Keila.Events.{Participant, Registration, Registrations}
  alias Keila.EventsTestHelper

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, %{"name" => "Club"})
    sender = insert!(:mailings_sender, project_id: project.id)

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Open day",
        "starts_at" => "2030-06-01T10:00:00Z",
        "ends_at" => "2030-06-01T12:00:00Z",
        "sender_id" => sender.id,
        "visibility" => "public",
        "max_guests" => "0",
        "language" => "en"
      })

    %{project: project, event: event, user: user}
  end

  defp open!(project, event, attrs \\ %{}) do
    EventsTestHelper.privacy_ready!(project, attrs)
    {:ok, event} = Events.open_registration(event, :system)
    event
  end

  @ada %{"first_name" => "Ada", "last_name" => "Baker", "email" => "ada@example.org"}

  defp register(conn, event, params),
    do:
      post(conn, Routes.public_registration_path(build_conn(), :new, event.id), %{
        "registration" => params
      })

  defp message do
    Repo.one!(from(m in Keila.Mailings.Message, order_by: [desc: m.inserted_at], limit: 1))
  end

  defp token_from_email do
    [_, token] = Regex.run(~r{/e/confirm/([\w-]+)}, message().text_body)
    token
  end

  defp confirm!(conn) do
    post(conn, Routes.public_registration_path(build_conn(), :confirm, token_from_email()))
  end

  defp contacts(project),
    do: Repo.all(from(c in Keila.Contacts.Contact, where: c.project_id == ^project.id))

  describe "readiness of the project (B4)" do
    test "registration cannot open before the controller is named", %{
      project: project,
      event: event
    } do
      assert {:error, :privacy_not_ready} = Events.open_registration(event, :system)
      refute Privacy.ready?(project.id)

      assert Privacy.missing(project.id) ==
               [
                 :data_controller,
                 :data_controller_address,
                 :data_controller_email,
                 :supervisory_authority,
                 :organisation_purposes
               ]
    end

    test "the page closes when the fields are emptied later", %{
      conn: conn,
      project: project,
      event: event
    } do
      event = open!(project, event)
      assert Registrations.open?(event)

      {:ok, _} = ProjectSettings.update(project.id, %{"supervisory_authority" => ""})
      refute Registrations.open?(event)

      assert conn
             |> get(Routes.public_registration_path(build_conn(), :new, event.id))
             |> html_response(404)
    end

    test "an appointed data protection officer needs a contact", %{project: project} do
      EventsTestHelper.privacy_ready!(project, %{"dpo_appointed" => "true"})
      assert Privacy.missing(project.id) == [:dpo_contact]

      EventsTestHelper.privacy_ready!(project, %{"dpo_contact" => "dpo@example.org"})
      assert Privacy.ready?(project.id)
    end
  end

  describe "consent for special categories of data (B2)" do
    setup %{project: project, event: event} do
      event = open!(project, event, %{"organisation_purposes" => ["political"]})
      %{event: event}
    end

    test "the box is shown, never pre-ticked", %{conn: conn, event: event} do
      html =
        conn
        |> get(Routes.public_registration_path(build_conn(), :new, event.id))
        |> html_response(200)

      assert html =~ ~s(name="registration[art9_consent]")
      refute html =~ ~r{name="registration\[art9_consent\]"[^>]*checked}
      assert html =~ "I expressly consent"
    end

    test "the registration is refused without it", %{conn: conn, event: event} do
      assert conn |> register(event, @ada) |> html_response(422) =~ "tick the box"
      assert Repo.all(Registration) == []
    end

    test "the consent moves to the participant and is kept with its wording", context do
      %{conn: conn, project: project, event: event} = context

      register(conn, event, Map.put(@ada, "art9_consent", "true"))

      assert [%{art9_consent_at: %DateTime{}, consent_version: version, consent_locale: "en"}] =
               Repo.all(Registration)

      assert version == Privacy.consent_version()

      confirm!(conn)
      assert Repo.all(Registration) == []

      assert [%{art9_consent_at: %DateTime{}, consent_version: ^version}] = Repo.all(Participant)

      assert [%{email: "ada@example.org"}] = contacts(project)
    end

    test "nothing is asked when no purpose is set", %{conn: conn, project: project, event: event} do
      EventsTestHelper.privacy_ready!(project, %{"organisation_purposes" => []})

      html =
        conn
        |> get(Routes.public_registration_path(build_conn(), :new, event.id))
        |> html_response(200)

      refute html =~ "art9_consent"
      assert conn |> register(event, @ada) |> html_response(200) =~ "Check your email"
    end
  end

  describe "withdrawing the consent (B3)" do
    setup %{project: project, event: event} do
      event = open!(project, event, %{"organisation_purposes" => ["religious"]})
      %{event: event}
    end

    defp registered!(conn, event) do
      register(conn, event, Map.put(@ada, "art9_consent", "true"))
      confirm!(conn)
      Repo.one!(Participant)
    end

    test "the withdraw link needs a click", context do
      %{conn: conn, event: event, project: project} = context
      participant = registered!(conn, event)

      url = Events.withdraw_url(participant)
      assert url =~ "/e/withdraw/"

      %{path: path} = URI.parse(url)
      page = conn |> recycle() |> get(path) |> html_response(200)
      assert page =~ "Withdraw consent and sign out"

      # Opening the link changes nothing.
      assert [%{email: "ada@example.org"}] = contacts(project)

      done = conn |> recycle() |> post(path) |> html_response(200)
      assert done =~ "Your consent is withdrawn"

      assert contacts(project) == []

      assert [%{state: :declined, contact_id: nil, consent_withdrawn_at: %DateTime{}}] =
               Repo.all(Participant)

      # Nothing of the person stays in the send log.
      assert Repo.all(
               from(m in Keila.Mailings.Message, where: m.recipient_email == "ada@example.org")
             ) == []
    end

    test "other links do not work for it", %{conn: conn, event: event} do
      participant = registered!(conn, event)
      reply_hmac = Events.reply_link_hmac(participant.id, participant.link_version)

      assert conn
             |> get("/e/withdraw/#{participant.id}/#{participant.link_version}/#{reply_hmac}")
             |> html_response(404)
    end

    test "the reply page has the button and it works", %{
      conn: conn,
      event: event,
      project: project
    } do
      participant = registered!(conn, event)

      conn =
        conn
        |> recycle()
        |> get(Events.reply_url(participant) |> URI.parse() |> Map.fetch!(:path))

      html =
        conn
        |> recycle()
        |> get(Routes.public_event_path(conn, :show, event.id))
        |> html_response(200)

      assert html =~ ~s(id="withdraw-form")
      [_, form] = Regex.run(~r{name="form" value="([^"]+)"}, html)

      done =
        conn
        |> recycle()
        |> post(Routes.public_event_path(conn, :withdraw_own, event.id), %{"form" => form})
        |> html_response(200)

      assert done =~ "Your consent is withdrawn"
      assert contacts(project) == []
    end

    test "a person who is registered for another event stays", context do
      %{conn: conn, event: event, project: project} = context

      participant = registered!(conn, event)

      sender = insert!(:mailings_sender, project_id: project.id)

      {:ok, other} =
        Events.create_event(project.id, %{
          "title" => "Other day",
          "starts_at" => "2031-06-01T10:00:00Z",
          "sender_id" => sender.id,
          "visibility" => "public"
        })

      [contact] = contacts(project)
      {:ok, _} = Events.add_participants(other, [contact.id], :system)

      Registrations.withdraw(participant)

      assert [%{email: "ada@example.org"}] = contacts(project)
    end
  end

  describe "retention (B5)" do
    setup %{project: project, event: event} do
      event = open!(project, event)
      %{event: event}
    end

    test "deletes name, email and the send log after the period, not before", context do
      %{conn: conn, event: event, project: project} = context

      register(conn, event, @ada)
      confirm!(conn)
      assert [_] = contacts(project)

      # The event is 2030-06-01; the default is three months.
      assert Registrations.erase_expired(~U[2030-08-31 00:00:00Z]) == 0
      assert [_] = contacts(project)

      assert Registrations.erase_expired(~U[2030-09-02 00:00:00Z]) == 1
      assert contacts(project) == []

      # The number of participants stays, without a name.
      assert Repo.aggregate(Participant, :count) == 1

      assert Repo.all(
               from(m in Keila.Mailings.Message, where: m.recipient_email == "ada@example.org")
             ) == []
    end

    test "uses the period of the project and never the trash", %{
      conn: conn,
      project: project,
      event: event
    } do
      {:ok, _} = ProjectSettings.update(project.id, %{"retention_months" => "1"})

      register(conn, event, @ada)
      confirm!(conn)

      assert Registrations.erase_expired(~U[2030-07-02 00:00:00Z]) == 1
      assert Repo.all(from(t in "trash_entries", select: t.id)) == []
    end

    test "a longer period needs a reason", %{project: project} do
      assert {:error, changeset} =
               ProjectSettings.update(project.id, %{"retention_months" => "12"})

      assert %{retention_reason: _} = Map.new(changeset.errors, fn {k, v} -> {k, v} end)

      assert {:ok, %{retention_months: 12}} =
               ProjectSettings.update(project.id, %{
                 "retention_months" => "12",
                 "retention_reason" => "Yearly event with a list for the next year"
               })
    end

    test "the worker runs the erasure", %{conn: conn, event: event, project: project} do
      register(conn, event, @ada)
      confirm!(conn)

      Repo.update_all(Keila.Events.Event,
        set: [starts_at: ~U[2020-01-01 10:00:00Z], ends_at: ~U[2020-01-01 12:00:00Z]]
      )

      assert :ok = perform_job(Keila.Events.RetentionWorker, %{})
      assert contacts(project) == []
    end
  end

  describe "who is written to (B6)" do
    setup %{project: project, event: event} do
      event = open!(project, event)
      %{event: event}
    end

    test "invitations to other events skip people who only registered", context do
      %{conn: conn, event: event, project: project} = context

      member = insert!(:contact, project_id: project.id, email: "member@example.org")
      register(conn, event, @ada)
      confirm!(conn)
      [ada] = Enum.filter(contacts(project), &(&1.email == "ada@example.org"))

      selected = Events.select_contacts(project.id, [], [member.id, ada.id], [])
      assert Enum.map(selected, & &1.email) == ["member@example.org"]
    end

    test "the group of an event is closed for campaigns after the event", context do
      %{conn: conn, event: event, project: project} = context

      register(conn, event, @ada)
      confirm!(conn)
      [group] = Keila.Contacts.get_project_segments(project.id)

      reach = fn now ->
        filter = %{"$and" => [Registrations.audience_filter(group, now), %{"status" => "active"}]}

        project.id
        |> Keila.Contacts.get_project_contacts(filter: filter)
        |> Enum.map(& &1.email)
      end

      assert reach.(~U[2030-05-31 00:00:00Z]) == ["ada@example.org"]
      assert reach.(~U[2030-06-01 13:00:00Z]) == []
    end

    test "another group with registrants is not reachable either", context do
      %{conn: conn, event: event, project: project} = context

      register(conn, event, @ada)
      confirm!(conn)

      {:ok, everyone} =
        Keila.Contacts.create_segment(project.id, %{"name" => "All", "filter" => %{}})

      filter = %{
        "$and" => [Registrations.audience_filter(everyone), %{"status" => "active"}]
      }

      assert Keila.Contacts.get_project_contacts(project.id, filter: filter) == []
    end
  end

  describe "last name (B8)" do
    test "is required by default and optional by setting", context do
      %{conn: conn, project: project, event: event} = context
      event = open!(project, event)
      params = Map.delete(@ada, "last_name")

      assert conn |> register(event, params) |> html_response(422)

      {:ok, _} = ProjectSettings.update(project.id, %{"last_name_optional" => "true"})
      assert conn |> register(event, params) |> html_response(200) =~ "Check your email"

      html =
        conn
        |> get(Routes.public_registration_path(build_conn(), :new, event.id))
        |> html_response(200)

      assert html =~ "(optional)"
    end
  end

  describe "pages and emails without tracking (B7) and the source link (B13)" do
    test "the pages load nothing from outside and the emails hold no images", context do
      %{conn: conn, project: project, event: event} = context
      event = open!(project, event, %{"organisation_purposes" => ["political"]})

      pages = [
        get(conn, Routes.public_registration_path(build_conn(), :new, event.id)),
        get(conn, Routes.public_registration_path(build_conn(), :privacy, event.id))
      ]

      for page <- pages do
        html = html_response(page, 200)
        refute html =~ "<script"
        refute html =~ "<img"

        refute html =~
                 ~r{(src|href)="https?://(?!github\.com/TS-LU/eventletter)[^"]*\.(css|js|woff2?)}
      end

      register(conn, event, Map.put(@ada, "art9_consent", "true"))
      mail = message()

      for body <- [mail.html_body, mail.text_body] do
        refute body =~ "<img"
        refute body =~ "pixel"
        refute body =~ "/q/o/"
      end

      refute mail.html_body =~ "<script"
    end

    test "the public pages link to the source of the running version", context do
      %{conn: conn, project: project, event: event} = context
      event = open!(project, event)
      version = Keila.Instance.current_version()
      link = ~s(href="https://github.com/TS-LU/eventletter/tree/v#{version}")

      assert conn
             |> get(Routes.public_registration_path(build_conn(), :new, event.id))
             |> html_response(200) =~ link

      register(conn, event, @ada)

      token = token_from_email()

      assert conn
             |> get(Routes.public_registration_path(build_conn(), :confirm, token))
             |> html_response(200) =~ link

      confirm!(conn)

      participant = Repo.one!(Participant)

      opened =
        conn
        |> recycle()
        |> get(Events.reply_url(participant) |> URI.parse() |> Map.fetch!(:path))

      assert opened |> recycle() |> get(redirected_to(opened)) |> html_response(200) =~ link
    end
  end
end
