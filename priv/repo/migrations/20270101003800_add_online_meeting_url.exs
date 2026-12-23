defmodule Keila.Repo.Migrations.AddOnlineMeetingUrl do
  use Ecto.Migration

  # The link to an online meeting of an event or a poll. Only columns of
  # EventLetter's own tables change.

  def change do
    alter table("events_events") do
      add :online_meeting_url, :text
    end

    alter table("polls") do
      add :online_meeting_url, :text
    end
  end
end
