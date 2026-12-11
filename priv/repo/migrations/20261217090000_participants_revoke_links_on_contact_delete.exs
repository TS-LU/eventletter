defmodule Keila.Repo.Migrations.ParticipantsRevokeLinksOnContactDelete do
  use Ecto.Migration

  # When a contact is deleted, the database sets `contact_id` of its event
  # and poll participants to NULL. These triggers also raise the link
  # version in the same statement, so personal links and sessions issued
  # before stop working, whichever way the contact was deleted.

  def up do
    execute """
    CREATE FUNCTION eventletter_revoke_links_on_contact_delete() RETURNS trigger AS $$
    BEGIN
      IF OLD.contact_id IS NOT NULL AND NEW.contact_id IS NULL THEN
        NEW.link_version := OLD.link_version + 1;
      END IF;
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql
    """

    for table <- ["events_participants", "poll_participants"] do
      execute """
      CREATE TRIGGER #{table}_revoke_links_on_contact_delete
      BEFORE UPDATE OF contact_id ON #{table}
      FOR EACH ROW EXECUTE FUNCTION eventletter_revoke_links_on_contact_delete()
      """
    end

    # Participants whose contact was deleted before this release.
    execute "UPDATE events_participants SET link_version = link_version + 1 WHERE contact_id IS NULL"

    execute "UPDATE poll_participants SET link_version = link_version + 1 WHERE contact_id IS NULL"
  end

  def down do
    for table <- ["events_participants", "poll_participants"] do
      execute "DROP TRIGGER #{table}_revoke_links_on_contact_delete ON #{table}"
    end

    execute "DROP FUNCTION eventletter_revoke_links_on_contact_delete()"
  end
end
