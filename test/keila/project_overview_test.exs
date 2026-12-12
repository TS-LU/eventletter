defmodule Keila.ProjectOverviewTest do
  use Keila.DataCase, async: true

  alias Keila.ProjectOverview

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  test "an empty project has no contacts, event or email", %{project: project} do
    assert %{contacts: 0, next_event: nil, last_campaign: nil} =
             ProjectOverview.summaries([project])[project.id]
  end

  test "shows the next event and the email sent last", %{project: project} do
    insert!(:contact, project_id: project.id)
    now = ~U[2027-05-01 12:00:00Z]

    for {title, starts_at} <- [
          {"Past", "2027-04-01T18:00:00Z"},
          {"Later", "2027-08-01T18:00:00Z"},
          {"Next", "2027-06-01T18:00:00Z"}
        ] do
      {:ok, _} =
        Keila.Events.create_event(project.id, %{"title" => title, "starts_at" => starts_at})
    end

    {:ok, cancelled} =
      Keila.Events.create_event(project.id, %{
        "title" => "Cancelled",
        "starts_at" => "2027-05-02T18:00:00Z"
      })

    cancelled |> Ecto.Changeset.change(state: :cancelled) |> Keila.Repo.update!()

    insert!(:mailings_campaign,
      project_id: project.id,
      subject: "Old",
      sent_at: ~U[2027-01-01 10:00:00Z]
    )

    insert!(:mailings_campaign,
      project_id: project.id,
      subject: "New",
      sent_at: ~U[2027-03-01 10:00:00Z]
    )

    insert!(:mailings_campaign, project_id: project.id, subject: "Draft")

    summary = ProjectOverview.summaries([project], now)[project.id]

    assert summary.contacts == 1
    assert summary.next_event.title == "Next"
    assert summary.last_campaign.subject == "New"
  end
end
