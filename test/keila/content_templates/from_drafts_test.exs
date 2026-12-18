defmodule Keila.ContentTemplates.FromDraftsTest do
  use Keila.DataCase, async: true
  import ExUnit.CaptureIO

  alias Keila.ContentTemplates
  alias Keila.ContentTemplates.FromDrafts
  alias Keila.Mailings

  setup do
    project = insert!(:project, group: insert!(:group))

    drafts =
      for subject <- ["TEMPLATE: General meeting [DATE]", "template Committee", "Newsletter May"] do
        {:ok, c} =
          Mailings.create_campaign(project.id, %{subject: subject, settings: %{type: :text}})

        c
      end

    sent = insert!(:mailings_campaign, project_id: project.id, sent_at: DateTime.utc_now(:second))
    %{project: project, drafts: drafts, sent: sent}
  end

  test "lists unsent drafts, optionally by prefix", %{project: project, sent: sent} do
    assert length(FromDrafts.drafts(project.id)) == 3
    refute Enum.any?(FromDrafts.drafts(project.id), &(&1.id == sent.id))

    assert ["template Committee", "TEMPLATE: General meeting [DATE]"] =
             project.id |> FromDrafts.drafts("Template") |> Enum.map(& &1.subject)
  end

  test "a campaign scheduled after the list query is skipped", %{
    project: project,
    drafts: [draft | _]
  } do
    owner = self()
    handler = make_ref()
    scheduled = DateTime.add(DateTime.utc_now(:second), 3600, :second)

    # Move the row to scheduled immediately after reading the draft list.
    :ok =
      :telemetry.attach(
        handler,
        [:keila, :repo, :query],
        fn _, _, _, _ ->
          if self() == owner do
            :telemetry.detach(handler)
            draft |> Ecto.Changeset.change(scheduled_for: scheduled) |> Repo.update!()
            send(owner, :scheduled)
          end
        end,
        nil
      )

    on_exit(fn -> :telemetry.detach(handler) end)
    assert {:ok, []} = FromDrafts.convert(project.id, [draft.id], delete: true)
    assert_received :scheduled
    assert Mailings.get_campaign(draft.id).scheduled_for == scheduled
    assert ContentTemplates.list_project_templates(project.id) == []
  end

  test "strips the prefix and separators" do
    assert FromDrafts.strip_prefix("TEMPLATE: General meeting", "template") == "General meeting"
    assert FromDrafts.strip_prefix("TEMPLATE - Board", "TEMPLATE") == "Board"
    assert FromDrafts.strip_prefix("Newsletter", "TEMPLATE") == "Newsletter"
    assert FromDrafts.strip_prefix("Newsletter", nil) == "Newsletter"
  end

  test "converts the chosen drafts and deletes them on request", %{
    project: project,
    drafts: [meeting, committee, newsletter]
  } do
    {:ok, [t1]} = FromDrafts.convert(project.id, [meeting.id], prefix: "TEMPLATE")
    assert t1.name == "General meeting [DATE]"
    assert t1.payload["subject"] == "General meeting [DATE]"
    assert Mailings.get_campaign(meeting.id)

    {:ok, [t2]} =
      FromDrafts.convert(project.id, [committee.id, "nmc_unknown"],
        prefix: "template",
        delete: true
      )

    assert t2.name == "Committee"
    refute Mailings.get_campaign(committee.id)
    assert Mailings.get_campaign(newsletter.id)
    assert length(ContentTemplates.list_project_templates(project.id)) == 2
  end

  test "an unknown option stops before changing drafts", %{project: project} do
    args = ["--project", project.id, "--prefx", "TEMPLATE", "--apply", "--delete"]
    capture_io(fn -> assert {:error, :usage} = FromDrafts.cli(args) end)

    assert length(FromDrafts.drafts(project.id)) == 3
    assert ContentTemplates.list_project_templates(project.id) == []
  end

  test "the command line lists by default and changes only with --apply", %{project: project} do
    output =
      capture_io(fn ->
        assert :ok = FromDrafts.cli(["--project", project.id, "--prefix", "TEMPLATE"])
      end)

    assert output =~ "2 draft(s)"
    assert output =~ "Dry run"
    assert ContentTemplates.list_project_templates(project.id) == []

    output =
      capture_io(fn ->
        assert :ok =
                 FromDrafts.cli(["--project", project.id, "--prefix", "TEMPLATE", "--apply"])
      end)

    assert output =~ "Created 2 template(s)."
    assert length(ContentTemplates.list_project_templates(project.id)) == 2

    capture_io(fn -> assert {:error, :usage} = FromDrafts.cli([]) end)
  end
end
