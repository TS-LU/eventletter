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

  test "a URI keeps its punctuation while the title uses TEXT escaping" do
    url = "https://example.org/a,b;c"
    ics = event(%{external_url: url, title: "A,B;C"}) |> Ics.build() |> unfold()
    assert ics =~ "URL:#{url}\r\n"
    assert ics =~ "SUMMARY:A\\,B\\;C\r\n"
  end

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

  # Builds in a separate process, so that a loop cannot block the test run.
  defp build_within(event, timeout) do
    task = Task.async(fn -> Ics.build(event) end)

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, ics} -> {:ok, ics}
      _ -> :timeout
    end
  end

  defp physical_lines(ics), do: ics |> String.split("\r\n", trim: true)

  test "a grapheme that is longer than a line does not stop the build" do
    title = "a" <> String.duplicate(<<0x0301::utf8>>, 50)

    assert {:ok, ics} = build_within(event(%{title: title}), 2_000)
    assert unfold(ics) =~ "SUMMARY:" <> title <> "\r\n"
    assert Enum.all?(physical_lines(ics), &(byte_size(&1) <= 75))
  end

  test "no physical line is longer than 75 octets" do
    descriptions = [
      String.duplicate("x", 200),
      String.duplicate("Ä", 150),
      "é " <> String.duplicate("日本", 60)
    ]

    for description <- descriptions do
      assert {:ok, ics} = build_within(event(%{description: description}), 2_000)

      assert Enum.all?(physical_lines(ics), &(byte_size(&1) <= 75))
      assert unfold(ics) =~ "DESCRIPTION:" <> description <> "\r\n"
    end
  end

  test "folded lines stay valid UTF-8" do
    assert {:ok, ics} =
             build_within(event(%{description: String.duplicate("Ä", 150)}), 2_000)

    assert Enum.all?(physical_lines(ics), &String.valid?/1)
  end

  test "a short line is not folded" do
    ics = event(%{title: "Short"}) |> Ics.build()

    assert ics =~ "SUMMARY:Short\r\n"
    refute ics =~ "\r\n "
  end
end
