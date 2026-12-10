defmodule Keila.Repo.Migrations.EventsAddSeries do
  use Ecto.Migration

  # Recurring events (ADR 0002, ADR 0006). A series creates occurrences as
  # draft events up to a horizon; `(series_id, occurrence_date)` is unique so
  # the generator can run again at any time.

  def change do
    create table("events_series") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :source_event_id, references("events_events", on_delete: :nilify_all)

      add :frequency, :integer, null: false
      add :interval, :integer, null: false, default: 1
      add :weekday_ordinal, :integer
      add :first_date, :date, null: false
      add :until, :date
      add :count, :integer
      add :horizon_days, :integer, null: false, default: 90
      add :skipped_dates, {:array, :date}, null: false, default: []

      timestamps(type: :utc_datetime)
    end

    create index("events_series", [:project_id])

    alter table("events_events") do
      add :series_id, references("events_series", on_delete: :nilify_all)
      add :occurrence_date, :date
    end

    create unique_index("events_events", [:series_id, :occurrence_date],
             where: "series_id IS NOT NULL"
           )
  end
end
