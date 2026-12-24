defmodule KeilaWeb.Mcp.PersonalDataTest do
  use KeilaWeb.ApiCase, async: false

  alias Keila.{Events, Polls, Privacy, Projects, ProjectSettings, Repo, Roles}
  alias Keila.Events.Participant
  alias Keila.InstanceKeys.RateWindow
  alias Keila.Mcp.{PersonalData, PurgeWorker, Retrieval}

  @confirmed %{
    "provider" => "Example AI Ltd",
    "business_account" => "true",
    "privacy_notice" => "true",
    "no_special_data" => "true"
  }

  setup %{project: project, user: user} do
    set(enabled: true, personal_data: true)
    RateWindow.reset()
    on_exit(&RateWindow.reset/0)

    # Every project of the instance has to answer
    for %{id: id} <- Repo.all(Projects.Project), do: purposes(id, ["none"])
    {:ok, _} = PersonalData.switch_on(project.id, @confirmed, user)
    since(project, -60)

    contact =
      insert!(:contact,
        project_id: project.id,
        email: "secret@example.org",
        first_name: "Ada",
        last_name: "Example",
        data: %{"note" => "secret"}
      )

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Summer party",
        "starts_at" => ~U[2099-06-01 18:00:00Z]
      })

    {:ok, _} = Events.add_participants(event, [contact.id], :system)
    %{contact: contact, event: event}
  end

  defp set(config) do
    old = Application.get_env(:keila, Keila.Mcp, [])
    Application.put_env(:keila, Keila.Mcp, config)
    on_exit(fn -> Application.put_env(:keila, Keila.Mcp, old) end)
  end

  defp purposes(project_id, purposes),
    do: {:ok, _} = Privacy.save(project_id, %{"organisation_purposes" => purposes}, nil)

  defp since(project, seconds) do
    project.id
    |> ProjectSettings.get_or_new()
    |> Ecto.Changeset.change(
      assistant_personal_since: DateTime.add(DateTime.utc_now(:second), seconds)
    )
    |> Repo.update!()
  end

  defp rpc(conn, method, params) do
    conn
    |> put_req_header("mcp-protocol-version", "2025-11-25")
    |> post_json("/mcp", %{"jsonrpc" => "2.0", "id" => 1, "method" => method, "params" => params})
    |> json_response(200)
    |> Map.fetch!("result")
  end

  defp tools(conn), do: for(tool <- rpc(conn, "tools/list", %{})["tools"], do: tool["name"])

  defp call(conn, name, arguments),
    do: rpc(conn, "tools/call", %{"name" => name, "arguments" => arguments})

  defp refused?(conn, event) do
    listed? = "list_participants" in tools(conn) or "list_poll_answers" in tools(conn)
    result = call(conn, "list_participants", %{"event_id" => event.id})
    not listed? and result["isError"] == true and not (Jason.encode!(result) =~ "Ada")
  end

  defp poll!(project, contact, attrs \\ %{}) do
    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Food",
            "kind" => "choice",
            "allow_remarks" => true,
            "options" => [%{"label" => "Soup"}, %{"label" => "Salad"}]
          },
          attrs
        )
      )

    {:ok, _} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    [participant] = Polls.get_poll_participants(poll)
    [_, salad] = poll.options
    {:ok, _} = Polls.answer_all(participant, %{salad.id => :yes}, remark: "secret remark")
    poll
  end

  describe "the tools" do
    test "return names and replies and nothing else", context do
      %{authorized_conn: conn, event: event} = context
      result = call(conn, "list_participants", %{"event_id" => event.id})

      assert result["structuredContent"] == %{
               "total" => 1,
               "offset" => 0,
               "people" => [%{"name" => "Ada Example", "reply" => "pending"}]
             }
    end

    test "never fall back to the email address", context do
      contact = insert!(:contact, project_id: context.project.id, first_name: nil, last_name: nil)
      odd = insert!(:contact, project_id: context.project.id, first_name: "x@example.org")
      {:ok, _} = Events.add_participants(context.event, [contact.id, odd.id], :system)

      result =
        call(context.authorized_conn, "list_participants", %{"event_id" => context.event.id})

      names = for person <- result["structuredContent"]["people"], do: person["name"]
      assert nil in names
      refute Jason.encode!(result) =~ "@"
    end

    test "leave out who ever consented to special categories of data", context do
      %{authorized_conn: conn, project: project, event: event} = context
      poll = poll!(project, context.contact)

      # The consent was given for another event
      {:ok, other} =
        Events.create_event(project.id, %{
          "title" => "Other",
          "starts_at" => ~U[2099-07-01 18:00:00Z]
        })

      {:ok, _} = Events.add_participants(other, [context.contact.id], :system)
      [participant] = Events.get_event_participants(other)

      people = fn ->
        for {tool, args} <- [
              {"list_participants", %{"event_id" => event.id}},
              {"list_poll_answers", %{"poll_id" => poll.id}}
            ],
            do: length(call(conn, tool, args)["structuredContent"]["people"])
      end

      assert people.() == [1, 1]

      participant
      |> Ecto.Changeset.change(art9_consent_at: DateTime.utc_now(:second))
      |> Repo.update!()

      assert people.() == [0, 0]

      :ok = Events.Registrations.withdraw(participant)
      assert Repo.get!(Participant, participant.id).art9_consent_at == nil
      assert people.() == [0, 0]
    end

    test "return the choices of a poll without remarks", context do
      poll = poll!(context.project, context.contact)
      result = call(context.authorized_conn, "list_poll_answers", %{"poll_id" => poll.id})
      content = result["structuredContent"]

      assert content["options"] == [
               %{"number" => 1, "option" => "Soup"},
               %{"number" => 2, "option" => "Salad"}
             ]

      assert [%{"name" => "Ada Example", "answers" => answers}] = content["people"]
      assert %{"number" => 2, "answer" => "yes"} in answers
      refute Jason.encode!(result) =~ "secret"
    end

    test "refuse anonymous polls and polls with a public link", context do
      anonymous = poll!(context.project, context.contact, %{"anonymous" => true})

      open = poll!(context.project, context.contact)

      Repo.insert!(%Polls.OpenSettings{
        poll_id: open.id,
        public_key: Polls.OpenSettings.new_public_key()
      })

      for poll <- [anonymous, open] do
        result = call(context.authorized_conn, "list_poll_answers", %{"poll_id" => poll.id})
        assert result["isError"]
        refute Jason.encode!(result) =~ "Ada"
      end
    end

    test "do not reach another project", context do
      {:ok, other} = Projects.create_project(context.user.id, params(:project))
      purposes(other.id, ["none"])
      contact = insert!(:contact, project_id: other.id)
      poll = poll!(other, contact)

      {:ok, event} =
        Events.create_event(other.id, %{"title" => "X", "starts_at" => ~U[2099-06-01 18:00:00Z]})

      conn = context.authorized_conn
      assert "list_participants" in tools(conn)
      assert call(conn, "list_participants", %{"event_id" => event.id})["isError"]
      assert call(conn, "list_poll_answers", %{"poll_id" => poll.id})["isError"]
    end

    test "are written down without names", context do
      call(context.authorized_conn, "list_participants", %{"event_id" => context.event.id})
      assert [retrieval] = PersonalData.list_retrievals(context.project.id)
      assert retrieval.tool == "list_participants"
      assert retrieval.people == 1
      assert retrieval.user_id == context.user.id

      # Other tools and refusals are not
      call(context.authorized_conn, "list_events", %{})
      call(context.authorized_conn, "list_participants", %{"event_id" => "x"})
      assert Repo.aggregate(Retrieval, :count) == 1

      Repo.update_all(Retrieval, set: [inserted_at: ~U[2020-01-01 00:00:00Z]])
      :ok = PurgeWorker.perform(%Oban.Job{})
      assert Repo.aggregate(Retrieval, :count) == 0
    end
  end

  describe "names are refused at once" do
    test "without the operator", %{authorized_conn: conn, event: event} do
      refute refused?(conn, event)
      set(enabled: true)
      assert refused?(conn, event)
    end

    test "after switching off", %{authorized_conn: conn, event: event} = context do
      {:ok, _} = PersonalData.switch_off(context.project.id, context.user)
      assert refused?(conn, event)
    end

    test "when this project gets a special purpose", context do
      purposes(context.project.id, ["political"])
      assert refused?(context.authorized_conn, context.event)
    end

    test "when another project has a special purpose or no answer", context do
      {:ok, other} = Projects.create_project(insert!(:user).id, %{name: "Other"})
      assert refused?(context.authorized_conn, context.event)
      purposes(other.id, ["none"])
      refute refused?(context.authorized_conn, context.event)
      purposes(other.id, ["religious"])
      assert refused?(context.authorized_conn, context.event)
    end

    test "for an access from before the switch",
         %{authorized_conn: conn, event: event} = context do
      since(context.project, 60)
      assert refused?(conn, event)
    end
  end

  test "a role without the page does not get the tools" do
    assert "list_participants" in names(:helper)
    refute "list_participants" in names(:reader)
    refute "list_poll_answers" in names(:reader)
    assert Roles.allows?(:helper, :participants)
  end

  defp names(role), do: for(tool <- Keila.Mcp.Tools.list(role, true), do: tool["name"])

  describe "switching on" do
    test "needs the provider and all confirmations", %{project: project, user: user} do
      {:ok, _} = PersonalData.switch_off(project.id, user)

      for key <- PersonalData.confirmations() do
        assert {:error, :unconfirmed} =
                 PersonalData.switch_on(project.id, Map.delete(@confirmed, key), user)
      end

      assert {:error, %Ecto.Changeset{}} =
               PersonalData.switch_on(project.id, %{@confirmed | "provider" => " "}, user)

      refute PersonalData.switched_on?(project.id)
    end

    test "is not possible while locked", %{project: project, user: user} do
      {:ok, _} = PersonalData.switch_off(project.id, user)
      purposes(project.id, ["trade_union"])
      assert {:error, :unavailable} = PersonalData.switch_on(project.id, @confirmed, user)
    end

    test "is in the privacy log", %{project: project, user: user} do
      {:ok, _} = PersonalData.switch_off(project.id, user)
      entries = for e <- Privacy.list_log(project.id), e.action == "assistant", do: e
      assert [%{new_value: nil}, %{new_value: "Example AI Ltd", user_email: email}] = entries
      assert email == user.email
    end
  end
end
