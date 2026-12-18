defmodule Keila.ContactsSegmentsTest do
  use Keila.DataCase, async: true
  alias Keila.{Contacts, Contacts.Segment, Projects}

  setup do
    _root = insert!(:group)
    user = insert!(:user)
    {:ok, project} = Projects.create_project(user.id, params(:project))

    %{project: project}
  end

  @tag :contacts_segments
  test "Create segment", %{project: project} do
    assert {:ok, %Segment{}} = Contacts.create_segment(project.id, params(:contacts_segment))
  end

  @tag :contacts_segments
  test "Edit segment", %{project: project} do
    segment = insert!(:contacts_segment, %{project_id: project.id})
    params = params(:contacts_segment, %{filter: %{"email" => "foo@bar.com"}})
    assert {:ok, updated_segment = %Segment{}} = Contacts.update_segment(segment.id, params)
    assert updated_segment.filter == params["filter"]
  end

  @tag :contacts_segments
  test "List project segments", %{project: project} do
    segment1 = insert!(:contacts_segment, %{project_id: project.id, name: "Z segment"})
    segment2 = insert!(:contacts_segment, %{project_id: project.id, name: "A segment"})
    _segment3 = insert!(:contacts_segment)

    assert segments = [%Segment{}, %Segment{}] = Contacts.get_project_segments(project.id)
    assert segment1 in segments
    assert segment2 in segments
    assert segment1 == Enum.at(segments, 1)
    assert segment2 == Enum.at(segments, 0)
  end

  @tag :contacts_segments
  test "a scheduled campaign keeps its audience when a segment is deleted", %{project: project} do
    group = insert!(:contacts_segment, project_id: project.id)
    other = insert!(:contacts_segment, project_id: project.id)

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        segment_id: group.id,
        scheduled_for: DateTime.add(DateTime.utc_now(:second), 3600, :second)
      )

    assert {:error, {:segment_in_use, [_]}} =
             Contacts.delete_project_segments(project.id, [other.id, group.id])

    assert {:error, {:segment_in_use, [_]}} = Contacts.delete_segment(group.id)
    assert Contacts.get_segment(other.id)
    assert Contacts.get_segment(group.id)
    assert Keila.Repo.reload!(campaign).segment_id == group.id
  end

  @tag :contacts_segments
  test "a segment of a draft stays, also while the draft is in the trash", %{project: project} do
    segment = insert!(:contacts_segment, project_id: project.id)

    draft =
      insert!(:mailings_campaign,
        project_id: project.id,
        segment_id: segment.id,
        subject: "Summer party"
      )

    assert {:error, {:segment_in_use, ["Summer party"]}} = Contacts.delete_segment(segment.id)

    :ok = Keila.Mailings.delete_project_campaigns(project.id, [draft.id])
    assert {:error, {:segment_in_use, ["Summer party"]}} = Contacts.delete_segment(segment.id)
    assert Contacts.get_segment(segment.id)
  end

  @tag :contacts_segments
  test "a segment of a sent campaign stays while it is in the trash", %{project: project} do
    segment = insert!(:contacts_segment, project_id: project.id)

    sent =
      insert!(:mailings_campaign,
        project_id: project.id,
        segment_id: segment.id,
        subject: "Spring party",
        sent_at: DateTime.utc_now(:second)
      )

    :ok = Keila.Mailings.delete_project_campaigns(project.id, [sent.id])
    assert {:error, {:segment_in_use, ["Spring party"]}} = Contacts.delete_segment(segment.id)
  end

  @tag :contacts_segments
  test "delete_segment and delete_project_segments", %{project: project} do
    segment1 = insert!(:contacts_segment, %{project_id: project.id})
    segment2 = insert!(:contacts_segment, %{project_id: project.id})
    segment3 = insert!(:contacts_segment)

    assert :ok =
             Contacts.delete_project_segments(project.id, [segment1.id, segment2.id, segment3.id])

    assert Contacts.get_project_segments(project.id) == []
    assert segment3 == Contacts.get_segment(segment3.id)

    assert segment3 == Contacts.get_segment(segment3.id)
    assert :ok = Contacts.delete_segment(segment3.id)
    assert nil == Contacts.get_segment(segment3.id)
  end
end
