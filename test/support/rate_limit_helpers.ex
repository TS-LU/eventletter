defmodule KeilaWeb.RateLimitHelpers do
  @moduledoc """
  Helpers for tests of the rate limits of public pages.

  The limits count per clock minute. A test that runs across a full minute
  starts again at zero, so it asks until it is refused. That happens at the
  latest after twice the limit and one more request.
  """
  import ExUnit.Assertions

  @doc """
  Calls `request` until it answers with 429 and returns that conn.

  Fails if a request up to `limit` is refused, if another request answers with
  something else than `ok_status`, or if nothing is ever refused. `request`
  receives the conn of the request before, starting with `conn`.
  """
  def assert_refused_after(conn, limit, ok_status, request) do
    Enum.reduce_while(1..(2 * limit + 1), conn, fn n, conn ->
      conn = request.(conn)

      if conn.status == 429 do
        assert n > limit, "refused at request #{n}, the limit is #{limit}"
        {:halt, conn}
      else
        assert conn.status == ok_status
        assert n <= 2 * limit, "not refused after #{n} requests, the limit is #{limit}"
        {:cont, conn}
      end
    end)
  end
end
