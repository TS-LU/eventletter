defmodule KeilaWeb.EventFormSectionsTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Events
  alias Keila.Events.Event
  @endpoint KeilaWeb.Endpoint

  @sections [
    {"event-when", ~w[title starts_at_local ends_at_local time_zone all_day]},
    {"event-place",
     ~w[location online_meeting_url meeting_point access_code access_code_in_emails]},
    {"event-description", ~w[description external_url external_organiser]},
    {"event-replies", ~w[reply_mode allow_maybe reply_deadline_local reply_deadline_days
        change_deadline_local change_deadline_days]},
    {"event-places", ~w[capacity visibility waitlist_enabled max_guests]},
    {"event-emails", ~w[sender_id language template_id signatur invitation_text]}
  ]

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    sender = insert!(:mailings_sender, project_id: project.id)
    %{conn: conn, project: project, sender: sender}
  end

  defp form(extra) do
    Map.merge(
      %{
        "title" => "Summer meeting",
        "starts_at_local" => "2099-03-02T19:30",
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "explicit"
      },
      extra
    )
  end

  defp document(conn), do: conn |> html_response(200) |> Floki.parse_document!()

  defp create(%{conn: conn, project: project}, params),
    do: post(conn, Routes.event_path(conn, :create, project.id), %{"event" => params})

  defp focused(document),
    do: document |> Floki.find("#event-form [autofocus]") |> Floki.attribute("name")

  defp summary_links(document),
    do: document |> Floki.find("#event-form-errors[role=alert] a") |> Floki.attribute("href")

  test "every field sits in its section and can be reached from the top", context do
    %{conn: conn, project: project} = context
    document = conn |> get(Routes.event_path(conn, :new, project.id)) |> document()

    ids = Enum.map(@sections, &elem(&1, 0))
    assert Floki.attribute(document, "#event-form section", "id") == ids

    assert Floki.attribute(document, "nav[aria-label=Sections] a", "href") ==
             Enum.map(ids, &("#" <> &1))

    for {id, fields} <- @sections do
      assert [_] = Floki.find(document, "section##{id}[aria-labelledby=#{id}-title][tabindex]")

      for field <- fields do
        assert Floki.find(document, "##{id} [name='event[#{field}]']") != [],
               "#{field} is missing in #{id}"
      end
    end

    assert Floki.find(document, "#event-description input[name='dossiers[present]']") != []
    assert Floki.find(document, "#event-form > div button") != []
    assert focused(document) == ["event[title]"]
    assert Floki.find(document, "#event-form-errors") == []
  end

  test "a failed save names the section and puts the cursor in the field", context do
    document = context |> create(form(%{"capacity" => "0"})) |> document()

    assert summary_links(document) == ["#event-places"]
    assert focused(document) == ["event[capacity]"]
    assert [_] = Floki.find(document, "#event-places .form-errors")
  end

  test "errors in several sections are listed in the order of the form", context do
    params =
      form(%{
        "ends_at_local" => "2099-03-02T18:00",
        "signatur" => "Not allowed!",
        "online_meeting_url" => "nonsense"
      })

    document = context |> create(params) |> document()

    assert summary_links(document) == ["#event-when", "#event-place", "#event-emails"]
    assert focused(document) == ["event[ends_at_local]"]
  end

  test "all fields are saved", context do
    %{conn: conn, project: project, sender: sender} = context

    conn =
      create(
        context,
        form(%{
          "ends_at_local" => "2099-03-02T21:00",
          "location" => "Town hall",
          "online_meeting_url" => "https://meet.example.com/room",
          "meeting_point" => "Main door",
          "access_code" => "4711",
          "access_code_in_emails" => "true",
          "description" => "Agenda follows.",
          "external_url" => "https://example.com/info",
          "external_organiser" => "Town library",
          "allow_maybe" => "true",
          "reply_deadline_days" => "3",
          "change_deadline_days" => "1",
          "capacity" => "20",
          "visibility" => "public",
          "waitlist_enabled" => "true",
          "max_guests" => "2",
          "sender_id" => sender.id,
          "language" => "fr",
          "signatur" => "anna",
          "invitation_text" => "Dear all"
        })
      )

    id = conn |> redirected_to() |> String.split("/") |> List.last()
    event = Events.get_project_event(project.id, id)

    assert %Event{
             title: "Summer meeting",
             location: "Town hall",
             online_meeting_url: "https://meet.example.com/room",
             meeting_point: "Main door",
             access_code: "4711",
             access_code_in_emails: true,
             description: "Agenda follows.",
             external_url: "https://example.com/info",
             external_organiser: "Town library",
             reply_mode: :explicit,
             allow_maybe: true,
             capacity: 20,
             visibility: :public,
             waitlist_enabled: true,
             max_guests: 2,
             signatur: "anna",
             invitation_text: "Dear all"
           } = event

    assert event.sender_id == sender.id
    assert event.ends_at
    assert event.reply_deadline
    assert event.change_deadline
  end

  test "after invitations were sent the reply mode stays fixed", context do
    %{conn: conn, project: project} = context
    path = context |> create(form(%{})) |> redirected_to()
    id = path |> String.split("/") |> List.last()

    Events.get_project_event(project.id, id)
    |> Ecto.Changeset.change(invitations_sent_at: DateTime.utc_now(:second))
    |> Keila.Repo.update!()

    document = conn |> get(Routes.event_path(conn, :edit, project.id, id)) |> document()

    assert Floki.find(document, "#event-replies select[name='event[reply_mode]']") == []
    assert focused(document) == ["event[title]"]

    # Save and Cancel again at the end of the form
    assert Floki.find(document, "#event-form > div button") != []
    assert Floki.find(document, "#event-form > div a[href='#{path}']") != []

    failed =
      conn
      |> put(Routes.event_path(conn, :update, project.id, id), %{
        "event" => %{"title" => ""}
      })
      |> document()

    assert summary_links(failed) == ["#event-when"]
    assert focused(failed) == ["event[title]"]
  end
end
