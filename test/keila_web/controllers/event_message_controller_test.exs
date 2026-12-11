defmodule KeilaWeb.EventMessageControllerTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo

  import Ecto.Query, only: [from: 2]
  import Keila.EventsTestHelper

  alias Keila.Events
  alias Keila.Events.{EventMessage, Notification}
  alias Keila.Repo
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {u1, _u2} = with_seed()
    {conn, project} = with_login_and_project(conn, user: u1)
    {event, [p1, _p2]} = published_event!(project, 2)
    {:ok, _} = Events.reply(p1, :accept)
    %{conn: conn, project: project, event: event}
  end

  test "write, check, test and send a message to a group", %{
    conn: conn,
    project: project,
    event: event
  } do
    show =
      html_response(
        get(conn, Routes.event_path(conn, :show, project.id, event.id, tab: :messages)),
        200
      )

    assert show =~ ~s(data-test="new-message")

    form =
      conn
      |> get(Routes.event_message_path(conn, :new, project.id, event.id))
      |> html_response(200)

    assert form =~ "Everyone who is coming"
    assert form =~ "(1)"

    path = Path.join(System.tmp_dir!(), "upload-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "%PDF-1.4 map")
    on_exit(fn -> File.rm(path) end)
    upload = %Plug.Upload{path: path, filename: "map.pdf", content_type: "application/pdf"}

    conn2 =
      post(conn, Routes.event_message_path(conn, :create, project.id, event.id), %{
        "message" => %{
          "group" => "accepted",
          "subject" => "Parking",
          "body" => "Park behind the hall."
        },
        "file" => upload
      })

    message = Repo.one!(EventMessage)
    check_path = Routes.event_message_path(conn, :show, project.id, event.id, message.id)
    assert redirected_to(conn2) == check_path

    check = html_response(get(conn, check_path), 200)
    assert check =~ "The message goes to 1 person."
    assert check =~ "File: map.pdf"
    assert check =~ "Park behind the hall."

    conn3 =
      post(conn, Routes.event_message_path(conn, :test, project.id, event.id, message.id))

    assert redirected_to(conn3) == check_path
    assert Repo.aggregate(from(n in Notification, where: n.kind == :message), :count) == 0

    conn4 =
      post(
        conn,
        Routes.event_message_path(conn, :send_message, project.id, event.id, message.id)
      )

    assert redirected_to(conn4) =~ event.id
    assert Repo.aggregate(from(n in Notification, where: n.kind == :message), :count) == 1

    show =
      for tab <- [:messages, :history], into: "" do
        html_response(
          get(conn, Routes.event_path(conn, :show, project.id, event.id, tab: tab)),
          200
        )
      end

    assert show =~ "Message sent (Everyone who is coming): 1"
    assert show =~ "Parking"

    # A sent message has no send button any more and cannot be edited.
    check = html_response(get(conn, check_path), 200)
    assert check =~ ~s(data-test="message-sent")
    refute check =~ "/send\""

    conn5 = get(conn, Routes.event_message_path(conn, :edit, project.id, event.id, message.id))
    assert redirected_to(conn5) == check_path
  end

  test "an empty form shows errors", %{conn: conn, project: project, event: event} do
    body =
      conn
      |> post(Routes.event_message_path(conn, :create, project.id, event.id), %{
        "message" => %{"group" => "accepted", "subject" => "", "body" => ""}
      })
      |> html_response(200)

    assert body =~ "message-form"
    assert Repo.aggregate(EventMessage, :count) == 0
  end

  test "a draft can be edited and deleted", %{conn: conn, project: project, event: event} do
    {:ok, message} =
      Events.EventMessages.create_message(event, %{
        "group" => "open",
        "subject" => "Numbers",
        "body" => "Please reply."
      })

    conn2 =
      put(conn, Routes.event_message_path(conn, :update, project.id, event.id, message.id), %{
        "message" => %{"subject" => "Numbers, please"}
      })

    assert redirected_to(conn2) =~ message.id
    assert Repo.reload!(message).subject == "Numbers, please"

    conn3 =
      delete(conn, Routes.event_message_path(conn, :delete, project.id, event.id, message.id))

    assert redirected_to(conn3) =~ event.id
    assert Repo.aggregate(EventMessage, :count) == 0
  end

  test "a message is only found under its own event", %{
    conn: conn,
    project: project,
    event: event
  } do
    {other, _} = published_event!(project, 1)

    {:ok, message} =
      Events.EventMessages.create_message(event, %{
        "group" => "open",
        "subject" => "Numbers",
        "body" => "Please reply."
      })

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.event_message_path(conn, :show, project.id, other.id, message.id))
    end
  end
end
