defmodule Keila.Repo.Migrations.ParticipantsClearRemarksOnContactDelete do
  use Ecto.Migration

  # A remark is free text of a person. When the contact is deleted, the answers
  # of a poll stay for the count, the remark does not. The trigger works
  # whichever way the contact was deleted.

  def up do
    execute """
    CREATE FUNCTION eventletter_clear_remark_on_contact_delete() RETURNS trigger AS $$
    BEGIN
      IF OLD.contact_id IS NOT NULL AND NEW.contact_id IS NULL THEN
        NEW.remark := NULL;
      END IF;
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql
    """

    execute """
    CREATE TRIGGER poll_participants_clear_remark_on_contact_delete
    BEFORE UPDATE OF contact_id ON poll_participants
    FOR EACH ROW EXECUTE FUNCTION eventletter_clear_remark_on_contact_delete()
    """

    # Remarks of contacts that were deleted before this release. This cannot
    # be undone.
    execute cleanup_sql()
  end

  @doc false
  def cleanup_sql, do: "UPDATE poll_participants SET remark = NULL WHERE contact_id IS NULL"

  def down do
    execute "DROP TRIGGER poll_participants_clear_remark_on_contact_delete ON poll_participants"
    execute "DROP FUNCTION eventletter_clear_remark_on_contact_delete()"
  end
end
