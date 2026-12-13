defmodule Keila.Events.MeetingPointTest do
  use ExUnit.Case, async: true

  alias Keila.Events.{Emails, Event, Ics}

  @event %Event{
    id: "evt_test",
    version: 1,
    title: "Excursion",
    starts_at: ~U[2030-06-01 08:00:00Z],
    time_zone: "Europe/Luxembourg",
    all_day: false,
    state: :published,
    language: "en",
    description: "Bring shoes.",
    meeting_point: "Station, 9:30",
    external_organiser: "Hiking club",
    updated_at: ~U[2030-05-01 08:00:00Z]
  }

  test "the meeting point and the organiser are lines of the event" do
    assert Emails.with_event_locale(@event, fn -> Emails.meeting_lines(@event) end) == [
             "Meeting point: Station, 9:30",
             "Organised by: Hiking club"
           ]

    assert Emails.meeting_lines(%{@event | meeting_point: nil, external_organiser: nil}) == []
  end

  test "the calendar entry says where to meet" do
    ics = Ics.build(@event) |> String.replace("\r\n ", "")

    assert ics =~
             "DESCRIPTION:Bring shoes.\\nMeeting point: Station\\, 9:30\\nOrganised by: Hiking club"
  end
end
