defmodule Keila.Polls.CalendarTimesTest do
  use ExUnit.Case, async: true
  alias Keila.Polls.CalendarTimes

  # As the file arrives: in pieces of `size` bytes
  defp read(ics, size \\ 16_384) do
    {state, step, finish} = CalendarTimes.collector()

    ics
    |> Stream.unfold(fn
      "" -> nil
      data -> {binary_slice(data, 0, size), binary_slice(data, size..-1//1)}
    end)
    |> Enum.reduce_while({:cont, state}, fn piece, {:cont, state} ->
      case step.(piece, state) do
        {:cont, state} -> {:cont, {:cont, state}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:cont, state} -> finish.(state)
      error -> error
    end
  end

  defp calendar(lines),
    do: Enum.join(["BEGIN:VCALENDAR"] ++ lines ++ ["END:VCALENDAR", ""], "\r\n")

  defp entry(lines), do: ["BEGIN:VEVENT"] ++ lines ++ ["END:VEVENT"]

  @full [
    "PRODID:-//SECRET//EN",
    "X-WR-CALNAME:SECRET",
    "BEGIN:VTIMEZONE",
    "TZID:SECRET",
    "BEGIN:STANDARD",
    "DTSTART:19990101T000000",
    "END:STANDARD",
    "END:VTIMEZONE",
    "BEGIN:VEVENT",
    "UID:SECRET@example.org",
    "SUMMARY:SECRET",
    " folded SECRET",
    "DTSTART;X-NOTE=SECRET;TZID=Europe/",
    " Luxembourg:20270212T1",
    "\t90000",
    "dtend;tzid=\"Europe/Luxembourg\":20270212T200000",
    "LOCATION;ALTREP=\"https://SECRET\":SECRET",
    "ATTENDEE;CN=SECRET:mailto:SECRET@example.org",
    "BEGIN:VALARM",
    "DTSTART:19990101T000000Z",
    "DESCRIPTION:SECRET",
    "END:VALARM",
    "STATUS:confirmed",
    "END:VEVENT",
    "BEGIN:VTODO",
    "DTSTART:19990101T000000Z",
    "SUMMARY:SECRET",
    "END:VTODO",
    "X-WR-TIMEZONE:Europe/Berlin"
  ]

  test "keeps the times and nothing else, however the file is cut into pieces" do
    ics = calendar(@full)

    for size <- [1, 2, 7, 100, 16_384] do
      assert {:ok, [entry]} = read(ics, size)

      assert [
               {"UID", %{}, <<_::binary-size(64)>>},
               {"DTSTART", %{"TZID" => "Europe/Luxembourg"} = params, "20270212T190000"},
               {"DTEND", %{"TZID" => "Europe/Luxembourg"}, "20270212T200000"},
               {"STATUS", %{}, "CONFIRMED"}
             ] = entry.properties

      assert map_size(params) == 1
      assert entry.zone == "Europe/Berlin"
      assert entry.readable?
      refute inspect(entry, limit: :infinity) =~ ~r/secret/i
    end
  end

  test "drops titles while the file is still arriving" do
    {state, step, _} = CalendarTimes.collector()
    start = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:SECRET\r\n SECRET\r\nLOCATION:SECRET\r\n"
    {:cont, state} = step.(start <> "DTSTART:2027", state)
    refute inspect(state, limit: :infinity, printable_limit: :infinity) =~ "SECRET"

    # What is kept must not hold on to the piece it was cut from.
    {:cont, state} = step.("0212T190000Z\r\nTRANSP:OPAQUE\r\nDTEND:2027", state)
    assert :binary.referenced_byte_size(state.buffer) < 100
    assert [{"DTSTART", _, value}] = state.entry.properties
    assert :binary.referenced_byte_size(value) < 100
  end

  test "takes line ends without a return, a byte order mark and several calendars" do
    one = calendar(["X-WR-TIMEZONE:Europe/Paris"] ++ entry(["DTSTART:20270101"]))
    two = calendar(entry(["DTSTART:20270102"]))
    ics = "\uFEFF" <> String.replace(one <> "\r\n" <> two, "\r\n", "\n")
    assert {:ok, [%{zone: "Europe/Paris"}, %{zone: nil}]} = read(ics)
  end

  test "says when an entry is damaged" do
    long = "RDATE:" <> Enum.map_join(1..10_000, ",", fn _ -> "20270212T190000Z" end)

    for line <- [
          "DTSTART;TZID=\"Eur:20270212T190000",
          "DTSTART:tomorrow at noon",
          "DTSTART:2027\\n0212",
          <<"DTSTART:2027", 255>>,
          <<"DTSTART;TZID=", 255, ":20270212T190000">>,
          "DTSTART",
          long,
          "RDATE:1" <> String.duplicate("\r\n " <> String.duplicate("1", 70), 1_000)
        ] do
      assert {:ok, [%{readable?: false}, %{readable?: true}]} =
               read(calendar(entry([line]) ++ entry(["DTSTART:20270212T190000Z"])))
    end
  end

  test "a damaged or endless title does no harm" do
    for title <- [<<"SUMMARY:", 255, 254>>, "SUMMARY:" <> String.duplicate("x", 300_000)] do
      ics = calendar(entry([title, "DTSTART:20270212T190000Z"]))
      assert {:ok, [%{readable?: true, properties: [{"DTSTART", _, _}]}]} = read(ics)
    end
  end

  test "an empty calendar is one, other files are not" do
    assert {:ok, []} = read(calendar(["VERSION:2.0"]))

    for file <- [
          "",
          "\r\n",
          "<!DOCTYPE html><html>Sign in</html>",
          String.duplicate("x", 200_000),
          <<255, 254, 0>>,
          "BEGIN:VCALENDAR\r\n",
          "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nEND:VCALENDAR\r\n",
          "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nDTSTART:20270212T190000Z\r\n",
          "BEGIN:VCARD\r\nEND:VCARD\r\n",
          calendar(["END:VEVENT"]),
          String.duplicate("BEGIN:VCALENDAR\r\n", 100)
        ] do
      assert {:error, :not_a_calendar} = read(file)
    end
  end

  test "a calendar with nothing but free and busy times isn't taken for an empty one" do
    lines = ["BEGIN:VFREEBUSY", "FREEBUSY:20270212T180000Z/PT1H", "END:VFREEBUSY"]
    assert {:error, :not_a_calendar} = read(calendar(lines))

    assert {:ok, [%{readable?: false, properties: []}, %{readable?: true}]} =
             read(calendar(lines ++ entry(["DTSTART:20270212T190000Z"])))
  end

  test "a damaged time zone of the calendar isn't taken for none" do
    for zone <- [<<255>>, "", String.duplicate("x", 200), String.duplicate("x", 200_000)] do
      ics = calendar(["X-WR-TIMEZONE:" <> zone] ++ entry(["DTSTART:20270212T190000"]))
      assert {:ok, [%{zone: "?"}]} = read(ics)
    end
  end

  test "stops at too many entries" do
    entries = List.duplicate("BEGIN:VEVENT\r\nEND:VEVENT", 20_000)
    assert {:ok, list} = read(calendar(entries))
    assert length(list) == 20_000
    assert {:error, :too_large} = read(calendar(["BEGIN:VEVENT\r\nEND:VEVENT" | entries]))
  end

  test "five megabytes are read quickly" do
    lines = ["UID:a", "DTSTART:20270212T190000Z", "DESCRIPTION:" <> String.duplicate("x", 400)]
    ics = calendar(lines |> entry() |> List.duplicate(10_000) |> List.flatten())
    {time, {:ok, _}} = :timer.tc(fn -> read(ics) end, :millisecond)
    assert time < 3_000
  end
end
