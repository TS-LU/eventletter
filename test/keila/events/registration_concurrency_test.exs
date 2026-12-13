defmodule Keila.Events.RegistrationConcurrencyTest do
  # Runs with real database connections outside the test sandbox, so that
  # parallel requests really overlap. The data is removed afterwards.
  use ExUnit.Case, async: false
  import Keila.Factory
  alias Ecto.Adapters.SQL.Sandbox
  alias Keila.{Events, Repo}
  alias Keila.Events.{Registration, Registrations}

  setup do
    %{user: user, account: account, project: project, sender: sender} =
      unboxed(fn ->
        user = insert!(:user)
        account = insert!(:account, group: insert!(:group))
        Keila.Accounts.set_user_account(user.id, account.id)
        {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
        sender = insert!(:mailings_sender, project_id: project.id)
        %{user: user, account: account, project: project, sender: sender}
      end)

    on_exit(fn ->
      unboxed(fn ->
        Keila.Projects.delete_project(project.id)
        # Emails that were enqueued, and the counts, are not tied to the project.
        Repo.delete_all(Oban.Job)
        Repo.delete_all(Keila.Events.RegistrationSend)
        Repo.delete_all(from_id(Keila.Auth.User, user.id))
        Repo.delete_all(from_id(Keila.Accounts.Account, account.id))
        Repo.delete_all(from_id(Keila.Auth.Group, account.group_id))
      end)
    end)

    %{project: project, sender: sender}
  end

  defp from_id(schema, id) do
    import Ecto.Query
    from(r in schema, where: r.id == ^id)
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  defp in_parallel(funs) do
    funs
    |> Enum.map(fn fun -> Task.async(fn -> unboxed(fun) end) end)
    |> Task.await_many(30_000)
  end

  defp open_event(project, sender, params) do
    {:ok, event} =
      Events.create_event(
        project.id,
        Map.merge(
          %{
            "title" => "Open day",
            "starts_at" => "2099-06-01T10:00:00Z",
            "sender_id" => sender.id,
            "visibility" => "public",
            "max_guests" => "0"
          },
          params
        )
      )

    Keila.EventsTestHelper.privacy_ready!(%{id: event.project_id})
    {:ok, event} = Events.open_registration(event, :system)
    event
  end

  defp pending(event, email) do
    token = "token-" <> email

    Repo.insert!(%Registration{
      project_id: event.project_id,
      event_id: event.id,
      email: email,
      first_name: "Ada",
      last_name: "Baker",
      token_hash: :crypto.hash(:sha256, token),
      expires_at: ~U[2099-01-01 00:00:00Z]
    })

    token
  end

  test "the last place goes to one of two registrations", %{project: project, sender: sender} do
    {event, tokens} =
      unboxed(fn ->
        event = open_event(project, sender, %{"capacity" => "1"})
        {event, Enum.map(["a@example.org", "b@example.org"], &pending(event, &1))}
      end)

    results = in_parallel(for token <- tokens, do: fn -> Registrations.confirm(token) end)

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :full})) == 1
    assert unboxed(fn -> Events.places_taken(event) end) == 1
  end

  test "cancellations at the same time move up as many as fit", %{
    project: project,
    sender: sender
  } do
    {event, participants} =
      unboxed(fn ->
        event =
          open_event(project, sender, %{"capacity" => "2", "waitlist_enabled" => "true"})

        participants =
          for n <- 1..4 do
            {:ok, participant} =
              Registrations.confirm(pending(event, "p#{n}@example.org"))

            participant
          end

        {event, participants}
      end)

    {going, waiting} = Enum.split(participants, 2)
    assert Enum.map(waiting, & &1.state) == [:waitlisted, :waitlisted]

    in_parallel(for participant <- going, do: fn -> Events.reply(participant, :decline) end)

    states = unboxed(fn -> Enum.map(waiting, &Events.get_participant(&1.id).state) end)
    assert states == [:accepted, :accepted]
    assert unboxed(fn -> Events.places_taken(event) end) == 2
  end

  test "participants added while invitations are sent are invited once", %{
    project: project,
    sender: sender
  } do
    {event, contact_ids} =
      unboxed(fn ->
        {:ok, event} =
          Events.create_event(project.id, %{
            "title" => "Course",
            "starts_at" => "2099-06-01T10:00:00Z",
            "sender_id" => sender.id
          })

        ids = for _ <- 1..20, do: insert!(:contact, project_id: project.id).id
        {:ok, _} = Events.add_participants(event, Enum.take(ids, 10), :system)
        {event, ids}
      end)

    [sent, added] =
      in_parallel([
        fn -> Events.send_invitations(event, :system) end,
        fn -> Events.add_participants(event, Enum.drop(contact_ids, 10), :system) end
      ])

    assert {:ok, first} = sent
    assert {:ok, 10} = added

    # Who came too late for the first round is invited by the second.
    assert {:ok, second} = unboxed(fn -> Events.send_invitations(event, :system) end)
    assert first + second == 20
    assert first in [10, 20]
  end
end
