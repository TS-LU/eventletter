defmodule Keila.ContentTemplates.EventTemplatesTest do
  use Keila.DataCase, async: true

  alias Keila.ContentTemplates
  alias Keila.ContentTemplates.{EventTemplates, Files}
  alias Keila.Events

  setup do
    project = insert!(:project, group: insert!(:group))
    sender = insert!(:mailings_sender, project_id: project.id)
    %{project: project, sender: sender}
  end

  defp pdf(name) do
    path = Path.join(System.tmp_dir!(), "et-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "%PDF-1.4 #{name}")
    on_exit(fn -> File.rm(path) end)
    %{path: path, filename: name}
  end

  test "a template checks the link to the online meeting when it is saved", %{
    project: project
  } do
    params = fn url ->
      %{"name" => "Board", "payload" => %{"title" => "Board", "online_meeting_url" => url}}
    end

    assert {:error, changeset} = EventTemplates.create(project.id, params.("http://example.org"))
    assert Keyword.has_key?(changeset.errors, :online_meeting_url)

    {:ok, template} = EventTemplates.create(project.id, params.(" https://example.org/board "))
    assert template.payload["online_meeting_url"] == "https://example.org/board"

    assert {:error, changeset} = EventTemplates.update(template, params.("javascript:alert(1)"))
    assert Keyword.has_key?(changeset.errors, :online_meeting_url)

    {:ok, event} = EventTemplates.create_event(template, "2027-03-11")
    assert event.online_meeting_url == "https://example.org/board"
  end

  test "an event becomes a template and the template a draft event on a new date", %{
    project: project,
    sender: sender
  } do
    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "General meeting",
        "location" => "Club house",
        "invitation_text" => "Dear members, the agenda is attached.",
        "starts_at" => "2026-03-12T18:30:00Z",
        "ends_at" => "2026-03-12T20:30:00Z",
        "reply_deadline" => "2026-03-05T18:30:00Z",
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "explicit",
        "allow_maybe" => true,
        "sender_id" => sender.id,
        "language" => "de"
      })

    {:ok, _} = Events.add_attachment(event, pdf("agenda.pdf"), :system)

    {:ok, template} = EventTemplates.create_from_event(event, "General meeting")
    assert template.kind == :event

    assert %{
             "title" => "General meeting",
             "start_time" => "19:30",
             "duration_minutes" => 120,
             "reply_deadline_days" => 7,
             "reply_mode" => "explicit",
             "allow_maybe" => true,
             "language" => "de"
           } = template.payload

    assert [%{filename: "agenda.pdf"}] = Files.list(template)

    {:ok, new_event} = EventTemplates.create_event(template, "2027-03-11", {:user, nil})

    assert new_event.state == :draft
    assert new_event.title == "General meeting"
    assert new_event.location == "Club house"
    assert new_event.reply_mode == :explicit
    assert new_event.starts_at == ~U[2027-03-11 18:30:00Z]
    assert new_event.ends_at == ~U[2027-03-11 20:30:00Z]
    assert new_event.reply_deadline == ~U[2027-03-04 18:30:00Z]
    assert new_event.sender_id == sender.id
    assert Events.get_event_participants(new_event) == []
    assert [%{filename: "agenda.pdf"}] = Events.get_event_attachments(new_event)

    assert Enum.any?(
             Events.get_audit_entries(new_event),
             &(&1.action == "created_from_template" and &1.new_state == "General meeting")
           )
  end

  test "renaming keeps event settings absent from the form", %{project: project} do
    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Meeting",
        "starts_at" => "2027-03-11T18:30:00Z",
        "reply_deadline" => "2027-03-04T18:30:00Z",
        "change_deadline" => "2027-03-10T18:30:00Z",
        "time_zone" => "Etc/UTC",
        "access_code_in_emails" => false
      })

    {:ok, base} = EventTemplates.create_from_event(event, "Meeting")
    fields = Map.drop(base.payload, ~w(change_deadline_days access_code_in_emails))
    {:ok, edited} = EventTemplates.update(base, %{"name" => "Renamed", "payload" => fields})
    {:ok, next} = EventTemplates.create_event(edited, "2027-03-18")

    assert next.reply_deadline == ~U[2027-03-11 18:30:00Z]
    assert next.change_deadline == ~U[2027-03-17 18:30:00Z]
    refute next.access_code_in_emails
  end

  test "a template from the form, all day, with an invalid date", %{project: project} do
    {:ok, template} =
      EventTemplates.create(project.id, %{
        "name" => "Summer party",
        "payload" => %{
          "title" => "Summer party",
          "all_day" => "true",
          "start_time" => "",
          "duration_minutes" => "",
          "reply_mode" => "info",
          "unknown" => "dropped"
        }
      })

    refute Map.has_key?(template.payload, "unknown")
    assert {:error, :invalid_date} = EventTemplates.create_event(template, "")

    {:ok, event} = EventTemplates.create_event(template, "2027-07-03")
    assert event.all_day
    assert event.reply_mode == :info
    assert [_] = ContentTemplates.list_project_templates(project.id, :event)
    assert [] = ContentTemplates.list_project_templates(project.id, :campaign)
  end
end
