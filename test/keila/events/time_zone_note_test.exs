defmodule Keila.Events.TimeZoneNoteTest do
  use ExUnit.Case, async: true

  alias Keila.Events.Emails
  alias Keila.Events.Event

  test "the offset follows the date" do
    assert Emails.time_zone_note([~U[2027-01-15 12:00:00Z]], "Europe/Luxembourg") ==
             "All times are local time in Luxembourg (UTC+1)."

    assert Emails.time_zone_note(
             [~U[2027-01-15 12:00:00Z], ~U[2027-07-15 12:00:00Z]],
             "Europe/Luxembourg"
           ) == "All times are local time in Luxembourg (UTC+1 / UTC+2)."
  end

  test "other zones, half hours and UTC" do
    assert Emails.time_zone_note([~U[2027-01-15 12:00:00Z]], "America/New_York") ==
             "All times are local time in New York (UTC−5)."

    assert Emails.time_zone_note([~U[2027-01-15 12:00:00Z]], "Asia/Kolkata") ==
             "All times are local time in Kolkata (UTC+5:30)."

    assert Emails.time_zone_note([~U[2027-01-15 12:00:00Z]], "Etc/UTC") == "All times are in UTC."
  end

  test "no note without a time of day" do
    event = %Event{
      all_day: true,
      starts_at: ~U[2027-01-15 00:00:00Z],
      time_zone: "Europe/Luxembourg"
    }

    refute Emails.event_time_zone_note(event)
    assert Emails.event_time_zone_note(%{event | reply_deadline: ~U[2027-01-10 17:00:00Z]})
    assert Emails.event_time_zone_note(%{event | all_day: false})
  end
end
