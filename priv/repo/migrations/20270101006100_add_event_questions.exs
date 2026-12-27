defmodule Keila.Repo.Migrations.AddEventQuestions do
  use Ecto.Migration

  # All columns are nullable, so that older entries of the trash can still be
  # restored.
  def up do
    alter table("events_events") do
      add :questions, :map
      add :ask_guest_names, :boolean
    end

    for table <- ["events_participants", "events_registrations"] do
      alter table(table) do
        add :answers, :map
        add :guest_names, {:array, :text}
      end
    end

    # Whatever unlinks the contact (deleting it, the retention period, the
    # restore of an event) also erases what that person wrote.
    execute """
    CREATE FUNCTION events_participants_forget_answers() RETURNS trigger AS $$
    BEGIN
      NEW.answers := NULL;
      NEW.guest_names := NULL;
      RETURN NEW;
    END
    $$ LANGUAGE plpgsql
    """

    execute """
    CREATE TRIGGER events_participants_forget_answers
    BEFORE INSERT OR UPDATE ON events_participants
    FOR EACH ROW WHEN (NEW.contact_id IS NULL)
    EXECUTE FUNCTION events_participants_forget_answers()
    """
  end

  def down do
    execute "DROP TRIGGER events_participants_forget_answers ON events_participants"
    execute "DROP FUNCTION events_participants_forget_answers()"

    alter table("events_events") do
      remove :questions
      remove :ask_guest_names
    end

    for table <- ["events_participants", "events_registrations"] do
      alter table(table) do
        remove :answers
        remove :guest_names
      end
    end
  end
end
