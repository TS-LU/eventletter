defmodule Keila.Events.EventEndedTest do
  use ExUnit.Case, async: true

  alias Keila.Events.Event

  test "an event with an end time has ended after that time" do
    event = %Event{
      starts_at: ~U[2030-11-14 18:30:00Z],
      ends_at: ~U[2030-11-14 20:30:00Z],
      time_zone: "Europe/Luxembourg"
    }

    refute Event.ended?(event, ~U[2030-11-14 20:30:00Z])
    assert Event.ended?(event, ~U[2030-11-14 20:30:01Z])
  end

  test "without an end time, the event ends at the end of its day in its time zone" do
    event = %Event{starts_at: ~U[2030-11-14 18:30:00Z], time_zone: "Europe/Luxembourg"}

    # 23:59:59 in Luxembourg (UTC+1) is 22:59:59 UTC
    refute Event.ended?(event, ~U[2030-11-14 22:59:59Z])
    assert Event.ended?(event, ~U[2030-11-14 23:00:00Z])
  end
end
