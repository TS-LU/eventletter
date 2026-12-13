defmodule Keila.Demo.SeedTest do
  use Keila.DataCase, async: false

  import Ecto.Query
  alias Keila.{Auth, Contacts, Events, Mailings, Polls, Repo, Trash}

  setup do
    saved = for k <- ~w(DEMO_LOGIN_EMAIL DEMO_LOGIN_PASSWORD), do: {k, System.get_env(k)}

    on_exit(fn ->
      for {k, v} <- saved, do: if(v, do: System.put_env(k, v), else: System.delete_env(k))
    end)

    # The root group exists after `Keila.ReleaseTasks.init/0`.
    Repo.insert!(%Keila.Auth.Group{name: "root"})
    System.put_env("DEMO_LOGIN_EMAIL", "visitor@example.org")
    System.put_env("DEMO_LOGIN_PASSWORD", "Another-Demo-Password")
    :ok
  end

  test "creates a normal user with a project full of invented data" do
    assert {:ok, project} = Keila.Demo.Seed.run()
    assert project.name == "Example Club"

    user = Repo.get_by!(Keila.Auth.User, email: "visitor@example.org")
    assert user.activated_at
    refute user.locale
    refute Auth.has_permission?(user.id, project.group_id, "administer_keila")

    assert {:ok, _} =
             Auth.find_user_by_credentials(%{
               email: user.email,
               password: "Another-Demo-Password"
             })

    contacts = Contacts.get_project_contacts(project.id)
    assert length(contacts) == 38
    assert Enum.all?(contacts, &String.ends_with?(&1.email, "@example.org"))
    assert length(Enum.uniq_by(contacts, & &1.email)) == length(contacts)
    assert length(Contacts.get_project_segments(project.id)) == 5

    campaigns = Mailings.get_project_campaigns(project.id)
    assert Enum.count(campaigns, & &1.sent_at) == 2
    assert Enum.count(campaigns, & &1.scheduled_for) == 1
    assert Enum.count(campaigns, &(is_nil(&1.sent_at) and is_nil(&1.scheduled_for))) == 1

    stats = Keila.CampaignStats.rows(Enum.filter(campaigns, & &1.sent_at))
    assert Enum.all?(stats, &(&1.opened > 0 and &1.clicked > 0))

    events = Events.get_project_events(project.id, period: :all)
    assert length(events) == 4
    assert Enum.count(events, &(&1.state == :published)) == 3

    assert [_ | _] = Polls.list_project_polls(project.id)

    assert Trash.counts(project.id) |> Map.values() |> Enum.sum() == 3
  end

  test "the seed never creates an email to be sent" do
    {:ok, _project} = Keila.Demo.Seed.run()
    refute Repo.exists?(from(m in Keila.Mailings.Message, where: m.status != :sent))

    assert Repo.aggregate(from(j in Oban.Job, where: like(j.worker, "%Notification%")), :count) ==
             0
  end

  test "a second run changes nothing" do
    {:ok, _} = Keila.Demo.Seed.run()
    assert {:error, :already_seeded} = Keila.Demo.Seed.run()
  end
end
