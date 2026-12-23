defmodule Keila.Polls.CalendarLimitTest do
  use ExUnit.Case, async: true

  alias Keila.Polls.CalendarLimit

  defp limit!(opts) do
    name = :"calendar_limit_#{System.unique_integer([:positive])}"
    start_supervised!({CalendarLimit, [name: name] ++ opts}, id: name)
    name
  end

  defp run(server, person, network \\ nil),
    do: CalendarLimit.run(person, network, fn -> :fetched end, server)

  test "counts attempts of a person for 15 minutes, as the privacy notice says" do
    assert CalendarLimit.person_window() == :timer.minutes(15)
  end

  test "allows a person five attempts" do
    server = limit!([])
    for _ <- 1..5, do: assert(run(server, 1) == :fetched)
    assert run(server, 1) == {:error, :busy}
    assert run(server, 2) == :fetched
  end

  test "allows the instance sixty attempts in a minute" do
    server = limit!(instance: {60, :timer.minutes(1)})
    for person <- 1..60, do: assert(run(server, person) == :fetched)
    assert run(server, 61) == {:error, :busy}
  end

  test "forgets an attempt and the person when the time has passed" do
    server = limit!(person: {1, 50}, instance: {100, 50})
    assert run(server, 1, "203.0.113.7") == :fetched
    assert run(server, 1, "203.0.113.7") == {:error, :busy}
    assert :sys.get_state(server).counts == %{{:person, 1} => 1, :instance => 1}

    Process.sleep(150)

    assert %{counts: counts, running: running} = :sys.get_state(server)
    assert counts == %{}
    assert running == %{}
    assert run(server, 1) == :fetched
  end

  test "runs one fetch at a time for a person and for a network" do
    server = limit!([])

    CalendarLimit.run(
      1,
      "203.0.113.7",
      fn ->
        assert run(server, 1) == {:error, :busy}
        assert run(server, 2, "203.0.113.7") == {:error, :busy}
        assert run(server, 2, "203.0.113.8") == :fetched
      end,
      server
    )

    assert run(server, 1, "203.0.113.7") == :fetched
  end

  test "frees the place when the request fails or is killed" do
    server = limit!([])

    assert_raise RuntimeError, fn ->
      CalendarLimit.run(1, "203.0.113.7", fn -> raise "broken" end, server)
    end

    assert run(server, 1, "203.0.113.7") == :fetched

    test = self()

    caller =
      spawn(fn ->
        CalendarLimit.run(
          2,
          "203.0.113.9",
          fn ->
            send(test, :fetching)
            Process.sleep(:infinity)
          end,
          server
        )
      end)

    assert_receive :fetching
    assert run(server, 2) == {:error, :busy}
    ref = Process.monitor(caller)
    Process.exit(caller, :kill)
    assert_receive {:DOWN, ^ref, _, _, _}
    # Answered after the server has seen that the caller is gone
    assert :sys.get_state(server).running == %{}
    assert run(server, 2, "203.0.113.9") == :fetched
  end

  test "keeps a network only while its fetch runs" do
    server = limit!([])
    assert run(server, 1, "203.0.113.7") == :fetched
    refute inspect(:sys.get_state(server)) =~ "203.0.113.7"
  end
end
