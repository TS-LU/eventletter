defmodule Keila.Repo.Migrations.PollsUnlinkAnonymousAnswers do
  use Ecto.Migration

  # Answers already stored for anonymous polls could be matched to a person by
  # their times and their order. Their votes are written anew in random order
  # with the time the poll was created, and the personal link is taken out of
  # the stored emails. No answer changes. There is nothing to restore on the
  # way down.

  def up, do: Enum.each(statements(), &execute/1)

  def down, do: :ok

  def statements do
    [
      "LOCK TABLE poll_votes IN EXCLUSIVE MODE",
      """
      CREATE TEMPORARY TABLE eventletter_ballots ON COMMIT DROP AS
      SELECT v.poll_id, v.option_id, v.participant_id, v.ballot_key, v.answer, p.inserted_at
      FROM poll_votes v JOIN polls p ON p.id = v.poll_id
      WHERE p.anonymous
      """,
      "DELETE FROM poll_votes WHERE poll_id IN (SELECT id FROM polls WHERE anonymous)",
      """
      INSERT INTO poll_votes
        (poll_id, option_id, participant_id, ballot_key, answer, inserted_at, updated_at)
      SELECT poll_id, option_id, participant_id, ballot_key, answer, inserted_at, inserted_at
      FROM eventletter_ballots
      ORDER BY random()
      """,
      """
      DO $$
      BEGIN
        IF (SELECT count(*) FROM eventletter_ballots) <>
           (SELECT count(*) FROM poll_votes v JOIN polls p ON p.id = v.poll_id WHERE p.anonymous)
        THEN
          RAISE EXCEPTION 'not every answer of the anonymous polls was written back';
        END IF;
      END $$
      """,
      "DROP TABLE eventletter_ballots",
      ~S"""
      UPDATE messages m SET
        html_body = regexp_replace(m.html_body,
          '[a-z]+://[^"''<>[:space:]]*/p/nplp_[A-Za-z0-9]+/([0-9]+)/[A-Za-z0-9_-]+',
          'https://answer-link.invalid/eventletter/\1', 'g'),
        text_body = regexp_replace(m.text_body,
          '[a-z]+://[^"''<>[:space:]]*/p/nplp_[A-Za-z0-9]+/([0-9]+)/[A-Za-z0-9_-]+',
          'https://answer-link.invalid/eventletter/\1', 'g')
      FROM poll_notifications n JOIN polls p ON p.id = n.poll_id
      WHERE n.message_id = m.id AND p.anonymous
        AND (m.html_body IS NOT NULL OR m.text_body IS NOT NULL)
      """
    ]
  end
end
