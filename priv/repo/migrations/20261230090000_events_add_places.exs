defmodule Keila.Repo.Migrations.EventsAddPlaces do
  use Ecto.Migration

  # Guests and a waiting list for events with a limited number of places
  # (ADR 0030). Only columns of EventLetter's own tables change.

  def change do
    alter table("events_events") do
      add :max_guests, :integer, null: false, default: 0
      add :waitlist_enabled, :boolean, null: false, default: false
    end

    alter table("events_participants") do
      add :waitlisted_at, :utc_datetime_usec
    end
  end
end
