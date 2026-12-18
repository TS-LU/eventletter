defmodule Keila.Repo.Migrations.PollNotificationsIndexTest do
  use Keila.DataCase, async: true

  test "poll notification references have a usable leading message_id index" do
    sql = """
    SELECT EXISTS (
      SELECT FROM pg_index i
      JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = i.indkey[0]
      WHERE i.indrelid = 'poll_notifications'::regclass
        AND a.attname = 'message_id' AND i.indisvalid AND i.indisready
    )
    """

    assert %{rows: [[true]]} = Keila.Repo.query!(sql)
  end
end
