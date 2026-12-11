defmodule Keila.Events.IcsTest do
  use ExUnit.Case, async: true

  alias Keila.Events.{Event, Ics}

  defp event(attrs) do
    struct!(
      %Event{
        id: "evt_test",
        version: 1,
        title: "Meeting",
        starts_at: ~U[2027-03-01 18:00:00Z],
        time_zone: "Europe/Luxembourg",
        all_day: false,
        state: :published,
        updated_at: ~U[2027-02-01 09:00:00Z]
      },
      attrs
    )
  end

  # Unfolds lines folded after 75 octets (RFC 5545, section 3.1).
  defp unfold(ics), do: String.replace(ics, "\r\n ", "")

  test "semicolons in title, location and description are escaped" do
    ics =
      event(%{
        title: "Board; annual meeting",
        location: "Hall; first floor",
        description: "Agenda; budget, elections"
      })
      |> Ics.build()
      |> unfold()

    assert ics =~ "SUMMARY:Board\\; annual meeting\r\n"
    assert ics =~ "LOCATION:Hall\\; first floor\r\n"
    assert ics =~ "DESCRIPTION:Agenda\\; budget\\, elections\r\n"
  end

  test "backslashes and line breaks are escaped" do
    ics = event(%{description: "Line one\nC:\\path"}) |> Ics.build() |> unfold()

    assert ics =~ "DESCRIPTION:Line one\\nC:\\\\path\r\n"
  end
end
