defmodule KeilaWeb.ApiEventControllerTest do
  use KeilaWeb.ApiCase

  alias Keila.Events

  defp other_project(user) do
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    project
  end

  defp event!(project, attrs \\ %{}) do
    {:ok, event} =
      Events.create_event(
        project.id,
        Map.merge(
          %{
            "title" => "Monthly meeting",
            "starts_at" => DateTime.utc_now() |> DateTime.add(10 * 86_400, :second)
          },
          attrs
        )
      )

    event
  end

  describe "authorization" do
    test "requests without a valid key are refused", %{conn: conn} do
      conn = get(conn, Routes.api_event_path(conn, :index))
      assert %{"errors" => [%{"status" => "403"}]} = json_response(conn, 403)

      conn = build_conn() |> put_token_header("unknown")
      conn = get(conn, Routes.api_event_type_path(conn, :index))
      assert json_response(conn, 403)
    end

    test "event types and events of other projects are not found", %{
      authorized_conn: conn,
      user: user
    } do
      other = other_project(user)
      {:ok, type} = Events.create_type(other.id, %{"name" => "Other"})
      event = event!(other)

      assert json_response(get(conn, Routes.api_event_type_path(conn, :show, type.id)), 404)
      assert json_response(get(conn, Routes.api_event_path(conn, :show, event.id)), 404)

      body = %{"data" => %{"title" => "Changed"}}

      assert json_response(
               patch_json(conn, Routes.api_event_path(conn, :update, event.id), body),
               404
             )

      body = %{"data" => %{"name" => "Changed"}}

      assert json_response(
               patch_json(conn, Routes.api_event_type_path(conn, :update, type.id), body),
               404
             )

      assert Events.get_event(event.id).title == "Monthly meeting"
    end
  end

  describe "event types" do
    test "list, create, show and update", %{authorized_conn: conn, project: project} do
      sender = insert!(:mailings_sender, project_id: project.id)

      body = %{
        "data" => %{
          "name" => "Monthly meeting",
          "reply_mode" => "explicit",
          "allow_maybe" => true,
          "reply_deadline_hours" => 48,
          "sender_id" => sender.id,
          "signatur" => "board"
        }
      }

      conn1 = post_json(conn, Routes.api_event_type_path(conn, :create), body)

      assert %{
               "data" => %{
                 "id" => "nevt_" <> _ = id,
                 "name" => "Monthly meeting",
                 "reply_mode" => "explicit",
                 "allow_maybe" => true,
                 "reply_deadline_hours" => 48,
                 "sender_id" => sender_id
               }
             } = json_response(conn1, 200)

      assert sender_id == to_string(sender.id)

      assert %{"data" => [%{"id" => ^id}], "meta" => %{"count" => 1}} =
               json_response(get(conn, Routes.api_event_type_path(conn, :index)), 200)

      assert %{"data" => %{"id" => ^id}} =
               json_response(get(conn, Routes.api_event_type_path(conn, :show, id)), 200)

      body = %{"data" => %{"name" => "Board meeting", "reply_deadline_hours" => nil}}
      conn2 = patch_json(conn, Routes.api_event_type_path(conn, :update, id), body)

      assert %{"data" => %{"name" => "Board meeting", "reply_deadline_hours" => nil}} =
               json_response(conn2, 200)
    end

    test "invalid fields are refused", %{authorized_conn: conn, user: user, project: project} do
      conn1 = post_json(conn, Routes.api_event_type_path(conn, :create), %{"data" => %{}})
      assert %{"errors" => _} = json_response(conn1, 400)

      body = %{"data" => %{"name" => "Meeting", "reply_mode" => "whenever"}}
      conn2 = post_json(conn, Routes.api_event_type_path(conn, :create), body)
      assert json_response(conn2, 400)

      foreign_sender = insert!(:mailings_sender, project_id: other_project(user).id)
      body = %{"data" => %{"name" => "Meeting", "sender_id" => foreign_sender.id}}
      conn3 = post_json(conn, Routes.api_event_type_path(conn, :create), body)
      assert json_response(conn3, 400)

      assert Events.get_project_types(project.id) == []
    end
  end

  describe "events" do
    test "creates a draft with the defaults of its type", %{
      authorized_conn: conn,
      project: project
    } do
      {:ok, type} =
        Events.create_type(project.id, %{
          "name" => "Monthly meeting",
          "reply_mode" => "explicit",
          "allow_maybe" => true
        })

      body = %{
        "data" => %{
          "type_id" => type.id,
          "title" => "January meeting",
          "location" => "Club house",
          "starts_at" => "2099-01-14T18:30:00Z",
          "ends_at" => "2099-01-14T20:30:00Z",
          "time_zone" => "Europe/Luxembourg",
          "access_code" => "4711"
        }
      }

      conn1 = post_json(conn, Routes.api_event_path(conn, :create), body)

      assert %{
               "data" => %{
                 "id" => "nev_" <> _ = id,
                 "state" => "draft",
                 "version" => 1,
                 "reply_mode" => "explicit",
                 "allow_maybe" => true,
                 "starts_at" => "2099-01-14T18:30:00Z",
                 "access_code" => "4711",
                 "invitations_sent_at" => nil
               }
             } = json_response(conn1, 200)

      event = Events.get_project_event(project.id, id)
      assert event.type_id == type.id
      assert Events.get_event_participants(event) == []
    end

    test "invalid fields are refused", %{authorized_conn: conn} do
      conn1 =
        post_json(conn, Routes.api_event_path(conn, :create), %{"data" => %{"title" => "x"}})

      assert json_response(conn1, 400)

      body = %{
        "data" => %{
          "title" => "Meeting",
          "starts_at" => "2099-01-14T18:30:00Z",
          "ends_at" => "2099-01-14T17:30:00Z"
        }
      }

      conn2 = post_json(conn, Routes.api_event_path(conn, :create), body)
      assert %{"errors" => _} = json_response(conn2, 400)

      body = %{"data" => %{"title" => "Meeting", "starts_at" => "next week"}}
      conn3 = post_json(conn, Routes.api_event_path(conn, :create), body)
      assert json_response(conn3, 400)
    end

    test "index metadata matches OpenAPI", %{authorized_conn: conn} do
      schema = KeilaWeb.Api.Schemas.EventsEvent.IndexResponse.schema()
      expected = schema.properties.meta.properties |> Map.keys() |> Enum.map(&to_string/1)
      response = json_response(get(conn, Routes.api_event_path(conn, :index)), 200)
      assert Enum.sort(Map.keys(response["meta"])) == Enum.sort(expected)
    end

    test "lists upcoming events by default", %{authorized_conn: conn, project: project} do
      upcoming = event!(project)

      past =
        event!(project, %{"starts_at" => DateTime.utc_now() |> DateTime.add(-86_400, :second)})

      upcoming_id = upcoming.id
      past_id = past.id

      assert %{"data" => [%{"id" => ^upcoming_id}]} =
               json_response(get(conn, Routes.api_event_path(conn, :index)), 200)

      assert %{"data" => [%{"id" => ^past_id}]} =
               json_response(get(conn, Routes.api_event_path(conn, :index, period: "past")), 200)

      assert %{"data" => data, "meta" => %{"count" => 2}} =
               json_response(get(conn, Routes.api_event_path(conn, :index, period: "all")), 200)

      assert length(data) == 2
    end

    test "capacity changes are recorded once without a new version", %{
      authorized_conn: conn,
      project: project,
      user: user
    } do
      event = event!(project)
      path = Routes.api_event_path(conn, :update, event.id)

      for _ <- 1..2 do
        reply = patch_json(conn, path, %{"data" => %{"capacity" => 12}})
        assert %{"data" => %{"capacity" => 12, "version" => 1}} = json_response(reply, 200)
      end

      assert [entry] = Events.get_audit_entries(event)
      assert entry.actor_id == to_string(user.id)
      assert entry.action == "event_updated"
    end

    test "updates an event and records the key's user", %{
      authorized_conn: conn,
      project: project,
      user: user
    } do
      event = event!(project)

      body = %{"data" => %{"title" => "Extraordinary meeting", "location" => "Town hall"}}
      conn1 = patch_json(conn, Routes.api_event_path(conn, :update, event.id), body)

      assert %{"data" => %{"title" => "Extraordinary meeting", "version" => 2}} =
               json_response(conn1, 200)

      assert [entry | _] = Events.get_audit_entries(event)
      assert entry.action == "event_updated"
      assert entry.actor_type == :user
      assert entry.actor_id == to_string(user.id)
    end

    test "a type's reply deadline is applied to an event created through the API", %{
      authorized_conn: conn,
      project: project
    } do
      {:ok, type} =
        Events.create_type(project.id, %{
          "name" => "Monthly meeting",
          "reply_deadline_hours" => 48
        })

      body = %{
        "data" => %{
          "type_id" => type.id,
          "title" => "January meeting",
          "starts_at" => "2099-01-14T18:30:00Z",
          "time_zone" => "Europe/Luxembourg"
        }
      }

      conn1 = post_json(conn, Routes.api_event_path(conn, :create), body)
      assert %{"data" => %{"id" => id}} = json_response(conn1, 200)

      assert Events.get_project_event(project.id, id).reply_deadline ==
               ~U[2099-01-12 18:30:00Z]

      # An explicit deadline wins over the type's default.
      body = put_in(body, ["data", "reply_deadline"], "2099-01-10T12:00:00Z")
      conn2 = post_json(conn, Routes.api_event_path(conn, :create), body)
      assert %{"data" => %{"id" => id}} = json_response(conn2, 200)

      assert Events.get_project_event(project.id, id).reply_deadline ==
               ~U[2099-01-10 12:00:00Z]
    end

    test "the reply mode cannot be changed after invitations were sent", %{
      authorized_conn: conn,
      project: project
    } do
      event = event!(project, %{"reply_mode" => "explicit"})

      event
      |> Ecto.Changeset.change(
        invitations_sent_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )
      |> Keila.Repo.update!()

      body = %{"data" => %{"reply_mode" => "opt_out", "title" => "Changed"}}
      conn1 = patch_json(conn, Routes.api_event_path(conn, :update, event.id), body)
      assert %{"errors" => [%{"status" => "400"}]} = json_response(conn1, 400)

      event = Events.get_event(event.id)
      assert event.reply_mode == :explicit
      assert event.title == "Monthly meeting"

      # Sending the current value again is accepted.
      body = %{"data" => %{"reply_mode" => "explicit", "title" => "Changed"}}
      conn2 = patch_json(conn, Routes.api_event_path(conn, :update, event.id), body)

      assert %{"data" => %{"reply_mode" => "explicit", "title" => "Changed"}} =
               json_response(conn2, 200)
    end

    test "a cancelled event cannot be changed", %{authorized_conn: conn, project: project} do
      event = event!(project)
      {:ok, _} = Events.cancel_event(event, :system)

      body = %{"data" => %{"title" => "Changed"}}
      conn1 = patch_json(conn, Routes.api_event_path(conn, :update, event.id), body)
      assert %{"errors" => [%{"status" => "400"}]} = json_response(conn1, 400)
    end
  end
end
