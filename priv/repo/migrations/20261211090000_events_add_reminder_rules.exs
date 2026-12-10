defmodule Keila.Repo.Migrations.EventsAddReminderRules do
  use Ecto.Migration

  # Reminder rules (ADR 0006). A rule belongs either to an event type, whose
  # rules are copied into new events, or to one event.

  def change do
    create table("events_reminder_rules") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :type_id, references("events_types", on_delete: :delete_all)
      add :event_id, references("events_events", on_delete: :delete_all)

      add :kind, :integer, null: false
      add :offset_hours, :integer, null: false
      add :only_open, :boolean, null: false, default: false
      add :enabled, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create index("events_reminder_rules", [:type_id])
    create index("events_reminder_rules", [:event_id])

    create constraint("events_reminder_rules", :events_reminder_rules_one_owner,
             check: "(type_id IS NULL) <> (event_id IS NULL)"
           )

    alter table("events_notifications") do
      add :reminder_rule_id, references("events_reminder_rules", on_delete: :nilify_all)
    end
  end
end
