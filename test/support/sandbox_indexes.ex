defmodule Keila.SandboxIndexes do
  @moduledoc """
  Unique indexes of the test database that hold only inside one test.

  Every test runs in a transaction that is rolled back at its end, and most
  tests create the same rows: the root group and the permission
  "administer_keila". With the plain unique index PostgreSQL makes the second
  test wait until the first one has ended, so tests that run at the same time
  queue behind each other, and on a slow machine they run into the ownership
  timeout. Here the indexes also contain the id of the transaction, so they
  still reject a duplicate inside one test but never one of another test.

  Only for the test database. The indexes keep their names, so that the
  errors of the changesets stay the same.
  """

  @indexes [
    {"root_group", "groups", "(parent_id IS NULL)", "id", "WHERE parent_id IS NULL"},
    {"permissions_name_index", "permissions", "name", "name", ""}
  ]

  def scope_to_transactions(repo) do
    # The unused argument keeps PostgreSQL from computing the value only once;
    # "IMMUTABLE" is what an index demands.
    repo.query!("""
    CREATE OR REPLACE FUNCTION sandbox_transaction(anyelement) RETURNS bigint
    LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN txid_current(); END'
    """)

    for {name, table, key, argument, where} <- @indexes do
      repo.query!("DROP INDEX IF EXISTS #{name}")

      repo.query!(
        "CREATE UNIQUE INDEX #{name} ON #{table} ((#{key}), sandbox_transaction(#{argument})) #{where}"
      )
    end

    :ok
  end
end
