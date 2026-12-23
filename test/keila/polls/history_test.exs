defmodule Keila.Polls.HistoryTest do
  use Keila.DataCase, async: false

  alias Keila.Polls
  alias Keila.Polls.{History, HistoryEntry}

  setup do
    project = insert!(:project, group: insert!(:group))
    user = insert!(:user)

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Board meeting",
        "description" => "First line\nSecond line",
        "time_zone" => "Europe/Luxembourg",
        "closes_at" => ~U[2099-02-20 11:00:30Z],
        "options" => [
          %{"starts_at" => ~U[2099-03-02 18:30:00Z]},
          %{"starts_at" => ~U[2099-03-03 18:30:00Z]}
        ]
      })

    %{poll: Polls.get_poll(poll.id), actor: {:user, user.id}, user: user}
  end

  defp entries(poll), do: elem(History.list(poll), 0)

  defp form(poll, options), do: %{"title" => poll.title, "options" => options}

  defp kept(option), do: %{"id" => option.id, "starts_at" => option.starts_at}

  test "saving without a change records nothing", %{poll: poll, actor: actor} do
    # As the form sends it: Windows line ends and times to the minute
    {:ok, saved} =
      Polls.update_poll(
        poll,
        form(poll, Enum.map(poll.options, &kept/1))
        |> Map.merge(%{
          "description" => "First line\r\nSecond line",
          "closes_at" => ~U[2099-02-20 11:00:00Z]
        })
      )

    :ok = History.record_edit(poll, saved, actor)
    assert entries(poll) == []
  end

  test "an edit names the changed settings and counts the dates, without values",
       %{poll: poll, actor: actor} do
    [first, _second] = poll.options
    moved = %{kept(first) | "starts_at" => ~U[2099-03-05 18:30:00Z]}
    added = %{"starts_at" => ~U[2099-03-09 18:30:00Z]}

    {:ok, saved} =
      Polls.update_poll(
        poll,
        form(poll, [moved, added]) |> Map.put("title", "Secret new title")
      )

    :ok = History.record_edit(poll, saved, actor)

    assert [%HistoryEntry{action: "edited", details: details}] = entries(poll)

    assert details == %{"fields" => ["title"], "added" => 1, "removed" => 1, "changed" => 1}
    refute inspect(details) =~ "Secret"
  end

  test "only signed-in organisers are recorded", %{poll: poll, actor: actor, user: user} do
    :ok = History.record(poll, :system, "opened")
    assert entries(poll) == []

    :ok = History.record(poll, actor, "opened")
    assert [%{user_id: user_id}] = entries(poll)
    assert user_id == user.id

    :ok = History.record_count(poll, actor, "invitations_sent", 0)
    assert length(entries(poll)) == 1
  end

  test "entries are removed after twelve months", %{poll: poll, actor: actor} do
    :ok = History.record(poll, actor, "opened")
    now = DateTime.utc_now()

    assert History.purge(DateTime.add(now, 364, :day)) == 0
    assert {[], false} = History.list(poll, DateTime.add(now, 366, :day))
    assert History.purge(DateTime.add(now, 366, :day)) == 1
    assert Repo.aggregate(HistoryEntry, :count) == 0
  end

  test "lists the newest fifty and says that there are more", %{poll: poll, actor: actor} do
    for _ <- 1..50, do: :ok = History.record(poll, actor, "reminder_sent")
    assert {entries, false} = History.list(poll)
    assert length(entries) == 50

    :ok = History.record(poll, actor, "archived")
    assert {[%{action: "archived"} | _] = entries, true} = History.list(poll)
    assert length(entries) == 50
  end

  test "says since when changes are recorded only for older polls", %{poll: poll} do
    assert History.recorded_since(poll) == nil

    older = %{poll | inserted_at: ~U[2020-01-01 00:00:00Z]}
    assert %Date{} = History.recorded_since(older)
  end

  test "the history goes with its poll", %{poll: poll, actor: actor} do
    :ok = History.record(poll, actor, "created")
    :ok = Polls.delete_poll(poll)
    assert Repo.aggregate(HistoryEntry, :count) == 0
  end
end
