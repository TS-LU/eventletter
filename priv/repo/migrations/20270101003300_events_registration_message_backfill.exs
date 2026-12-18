defmodule Keila.Repo.Migrations.EventsRegistrationMessageBackfill do
  use Ecto.Migration

  # Sign-ups that are still waiting at the time of the upgrade get the link to
  # their confirmation email, so that both are removed together. The email is
  # the one whose confirmation link carries the token of the sign-up. If more
  # than one email fits, none is linked.
  def up, do: execute(backfill_sql())

  def down, do: :ok

  def backfill_sql do
    """
    UPDATE events_registrations AS r
    SET message_id = found.id
    FROM (
      SELECT s.id AS registration_id, (array_agg(m.id))[1] AS id
      FROM events_registrations AS s
      JOIN messages AS m
        ON m.project_id = s.project_id
        AND m.recipient_email = s.email
        AND m.campaign_id IS NULL
        AND sha256(
          convert_to(substring(m.text_body from '/e/confirm/([A-Za-z0-9_-]+)'), 'UTF8')
        ) = s.token_hash
      WHERE s.message_id IS NULL
      GROUP BY s.id
      HAVING count(*) = 1
    ) AS found
    WHERE r.id = found.registration_id
    """
  end
end
