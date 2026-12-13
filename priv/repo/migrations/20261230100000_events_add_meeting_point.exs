defmodule Keila.Repo.Migrations.EventsAddMeetingPoint do
  use Ecto.Migration

  # Meeting point and, for events somebody else organises, the organiser.
  # Only columns of EventLetter's own tables change.

  def change do
    alter table("events_events") do
      add :meeting_point, :string
      add :external_organiser, :string
    end
  end
end
