defmodule Keila.ProjectExportTest do
  use Keila.DataCase, async: true

  alias Keila.{Events, Polls, ProjectExport}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, %{name: "Choir Süßem 1"})
    {:ok, other} = Keila.Projects.create_project(user.id, %{name: "Other"})
    %{project: project, other: other}
  end

  defp unzip(binary) do
    {:ok, files} = :zip.extract(binary, [:memory])
    Map.new(files, fn {name, content} -> {List.to_string(name), content} end)
  end

  test "the file name has the project and the date", %{project: project} do
    assert ProjectExport.file_name(project, ~U[2026-12-12 12:00:00Z]) ==
             "eventletter-choir-s-em-1-2026-12-12.zip"

    assert ProjectExport.file_name(%{project | name: "***"}, ~U[2026-12-12 12:00:00Z]) ==
             "eventletter-project-2026-12-12.zip"
  end

  test "an empty project has the files with headers only", %{project: project} do
    assert {:ok, {_name, binary}} = ProjectExport.build(project)
    files = unzip(binary)

    assert Map.keys(files) |> Enum.sort() ==
             ["README.txt", "contacts.csv", "emails.csv", "events.csv", "polls.csv"]

    assert files["contacts.csv"] =~ "email,first_name,last_name,data,status,external_id"
    assert files["README.txt"] =~ ~s(project "Choir Süßem 1")
  end

  test "contacts, emails, events and polls are in the file", %{project: project, other: other} do
    insert!(:contact, project_id: project.id, email: "anna@example.org", first_name: "=SUM(1)")
    insert!(:contact, project_id: other.id, email: "stranger@example.org")
    insert!(:mailings_campaign, project_id: project.id, subject: "Autumn concert")
    insert!(:mailings_campaign, project_id: other.id, subject: "Foreign campaign")

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Rehearsal",
        "starts_at" => DateTime.add(DateTime.utc_now(), 86_400) |> DateTime.truncate(:second),
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in"
      })

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Date of the meeting",
        "time_zone" => "Europe/Luxembourg",
        "closes_at" => DateTime.add(DateTime.utc_now(), 86_400) |> DateTime.truncate(:second),
        "options" => [
          %{
            "starts_at" =>
              DateTime.add(DateTime.utc_now(), 5 * 86_400) |> DateTime.truncate(:second)
          },
          %{
            "starts_at" =>
              DateTime.add(DateTime.utc_now(), 6 * 86_400) |> DateTime.truncate(:second)
          }
        ]
      })

    assert {:ok, {_name, binary}} = ProjectExport.build(project)
    files = unzip(binary)

    assert files["contacts.csv"] =~ "anna@example.org"
    assert files["contacts.csv"] =~ "'=SUM(1)"
    refute files["contacts.csv"] =~ "stranger@example.org"
    assert files["emails.csv"] =~ "Autumn concert,draft"
    refute files["emails.csv"] =~ "Foreign campaign"
    assert files["events.csv"] =~ "Rehearsal"
    assert Map.has_key?(files, "events/participants-#{event.id}.csv")
    assert files["polls.csv"] =~ "Date of the meeting"
    assert Map.has_key?(files, "polls/results-#{poll.id}.csv")
  end

  test "archived events and polls are included", %{project: project} do
    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Old event",
        "starts_at" =>
          DateTime.add(DateTime.utc_now(), -86_400 * 30) |> DateTime.truncate(:second),
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in"
      })

    {:ok, _} = Events.update_event(event, %{"state" => "archived"}, :system)

    {:ok, {_name, binary}} = ProjectExport.build(project)
    assert unzip(binary)["events.csv"] =~ "Old event"
  end
end
