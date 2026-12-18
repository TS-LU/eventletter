defmodule Keila.LoginThrottleTest do
  use Keila.DataCase, async: true
  alias Keila.LoginThrottle

  @t0 ~U[2026-12-11 10:00:00Z]
  @account {:account, "member@example.org"}

  defp fail(n, at, subjects \\ [@account]) do
    for _ <- 1..n, do: LoginThrottle.record_failure(:login, subjects, at)
  end

  test "five failures lock the address for five minutes" do
    fail(4, @t0)
    assert LoginThrottle.check(:login, [@account], @t0) == :ok

    [{_, {:locked, until}}] = LoginThrottle.record_failure(:login, [@account], @t0)
    assert until == DateTime.add(@t0, 5, :minute)
    assert LoginThrottle.check(:login, [@account], @t0) == {:locked, 5}
    assert LoginThrottle.check(:login, [@account], DateTime.add(@t0, 4, :minute)) == {:locked, 1}
    assert LoginThrottle.check(:login, [@account], DateTime.add(@t0, 5, :minute)) == :ok
  end

  test "reserved attempts count before the password is checked" do
    results = for _ <- 1..6, do: LoginThrottle.reserve(:login, [@account], @t0)
    assert Enum.count(results, &(&1 == :ok)) == 5
    assert {:locked, 5, [{@account, {:locked, _}}]} = List.last(results)
  end

  test "a successful attempt gives the reservation back" do
    ip = {:ip, "203.0.113.7"}
    :ok = LoginThrottle.reserve(:login, [@account, ip], @t0)
    LoginThrottle.release(:login, [@account, ip])
    assert Repo.all(Keila.LoginThrottle.Entry) |> Enum.map(& &1.failures) == [0]
  end

  test "the address is normalized and stored only as a hash" do
    fail(5, @t0, [{:account, " Member@Example.org "}])
    assert {:locked, _} = LoginThrottle.check(:login, [@account], @t0)
    refute Repo.all(Keila.LoginThrottle.Entry) |> Enum.any?(&(&1.key =~ "@"))
  end

  test "further locks in the window double up to 60 minutes" do
    # Each round starts one minute after the previous lock ended.
    {locks, _} =
      Enum.map_reduce(1..6, @t0, fn _, at ->
        fail(4, at)
        [{_, {:locked, until}}] = LoginThrottle.record_failure(:login, [@account], at)
        {DateTime.diff(until, at, :minute), DateTime.add(until, 1, :minute)}
      end)

    assert locks == [5, 10, 20, 40, 60, 60]
  end

  test "after a quiet window the lock starts at five minutes again" do
    fail(5, @t0)
    later = DateTime.add(@t0, 5 + 16, :minute)
    fail(4, later)
    [{_, {:locked, until}}] = LoginThrottle.record_failure(:login, [@account], later)
    assert DateTime.diff(until, later, :minute) == 5
  end

  test "clear resets the counter of the address" do
    fail(4, @t0)
    LoginThrottle.clear(:login, @account)
    fail(4, @t0)
    assert LoginThrottle.check(:login, [@account], @t0) == :ok
  end

  test "an IP address is locked after 30 failures for 15 minutes" do
    ip = {:ip, "203.0.113.7"}

    for i <- 1..29,
        do: LoginThrottle.record_failure(:login, [{:account, "a#{i}@example.org"}, ip], @t0)

    assert LoginThrottle.check(:login, [ip], @t0) == :ok
    LoginThrottle.record_failure(:login, [{:account, "z@example.org"}, ip], @t0)
    assert LoginThrottle.check(:login, [{:account, "new@example.org"}, ip], @t0) == {:locked, 15}
  end

  test "the sign-in and the reset form count separately" do
    fail(5, @t0)
    assert LoginThrottle.check(:reset, [@account], @t0) == :ok
  end

  test "a successful sign-in preserves the last lock notice" do
    fail(5, @t0)
    assert LoginThrottle.claim_notice(:login, @account, @t0)
    later = DateTime.add(@t0, 6, :minute)
    assert :ok = LoginThrottle.reserve(:login, [@account], later)
    assert :ok = LoginThrottle.release(:login, [@account])
    fail(5, later)
    assert LoginThrottle.check(:login, [@account], later) == {:locked, 5}
    refute LoginThrottle.claim_notice(:login, @account, later)
    assert LoginThrottle.claim_notice(:login, @account, DateTime.add(@t0, 61, :minute))
  end

  test "a notice is claimed at most once an hour" do
    fail(5, @t0)
    assert LoginThrottle.claim_notice(:login, @account, @t0)
    refute LoginThrottle.claim_notice(:login, @account, DateTime.add(@t0, 30, :minute))
    assert LoginThrottle.claim_notice(:login, @account, DateTime.add(@t0, 61, :minute))
  end
end
