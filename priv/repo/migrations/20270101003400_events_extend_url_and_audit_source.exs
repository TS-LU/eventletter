defmodule Keila.Repo.Migrations.EventsExtendUrlAndAuditSource do
  use Ecto.Migration

  def up do
    alter table(:events_events) do
      modify :external_url, :text
    end

    alter table(:events_audit_entries) do
      modify :old_state, :text
    end
  end

  def down do
    execute "LOCK TABLE events_events, events_audit_entries IN ACCESS EXCLUSIVE MODE"

    execute """
    DO $$
    BEGIN
      IF EXISTS (SELECT FROM events_events WHERE length(external_url) > 255)
        OR EXISTS (SELECT FROM events_audit_entries WHERE length(old_state) > 255)
      THEN
        RAISE EXCEPTION 'Cannot shorten event fields without losing data';
      END IF;
    END $$;
    """

    alter table(:events_events) do
      modify :external_url, :string
    end

    alter table(:events_audit_entries) do
      modify :old_state, :string
    end
  end
end
