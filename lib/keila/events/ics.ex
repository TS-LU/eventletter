defmodule Keila.Events.Ics do
  @moduledoc """
  Builds an iCalendar (RFC 5545) file for one event.

  The UID is stable per event and `SEQUENCE` is the event version, so
  calendar apps update the entry when the event changes. Attendee lists are
  never included.
  """

  alias Keila.Events.Event

  @spec build(Event.t()) :: String.t()
  def build(%Event{} = event) do
    host = KeilaWeb.Endpoint.config(:url)[:host] || "eventletter"

    lines =
      [
        "BEGIN:VCALENDAR",
        "VERSION:2.0",
        "PRODID:-//Eventletter//Events//EN",
        "CALSCALE:GREGORIAN",
        "METHOD:PUBLISH",
        "BEGIN:VEVENT",
        "UID:#{event.id}@#{host}",
        "SEQUENCE:#{event.version}",
        "DTSTAMP:#{format_utc(event.updated_at || DateTime.utc_now())}",
        time_lines(event),
        "SUMMARY:#{escape(event.title)}",
        location_line(event),
        description(event),
        url_line(event.external_url || event.online_meeting_url),
        "STATUS:#{if event.state == :cancelled, do: "CANCELLED", else: "CONFIRMED"}",
        "END:VEVENT",
        "END:VCALENDAR"
      ]
      |> List.flatten()
      |> Enum.reject(&is_nil/1)

    Enum.map_join(lines, "", &(fold(&1) <> "\r\n"))
  end

  # Without a place, the online meeting is the place: calendar apps offer to
  # join from there.
  defp location_line(event) do
    if place = event.location || event.online_meeting_url, do: "LOCATION:#{escape(place)}"
  end

  # The online meeting and the meeting point belong to what people read in
  # their calendar.
  defp description(event) do
    meeting =
      Keila.Events.Emails.with_event_locale(event, fn ->
        online =
          if url = event.online_meeting_url,
            do: Keila.Events.Emails.online_meeting_line(url)

        [online | Keila.Events.Emails.meeting_lines(event)]
      end)

    text = [event.description | meeting] |> Enum.reject(&is_nil/1) |> Enum.join("\n")

    if text != "", do: "DESCRIPTION:#{escape(text)}"
  end

  defp time_lines(%Event{all_day: true} = event) do
    start_date = local_date(event.starts_at, event.time_zone)
    end_date = local_date(event.ends_at || event.starts_at, event.time_zone) |> Date.add(1)

    [
      "DTSTART;VALUE=DATE:#{Calendar.strftime(start_date, "%Y%m%d")}",
      "DTEND;VALUE=DATE:#{Calendar.strftime(end_date, "%Y%m%d")}"
    ]
  end

  defp time_lines(%Event{} = event) do
    ends_at = event.ends_at || DateTime.add(event.starts_at, 3600, :second)
    ["DTSTART:#{format_utc(event.starts_at)}", "DTEND:#{format_utc(ends_at)}"]
  end

  defp local_date(datetime, tz) do
    case DateTime.shift_zone(datetime, tz) do
      {:ok, local} -> DateTime.to_date(local)
      _ -> DateTime.to_date(datetime)
    end
  end

  defp format_utc(datetime) do
    datetime |> DateTime.shift_zone!("Etc/UTC") |> Calendar.strftime("%Y%m%dT%H%M%SZ")
  end

  defp url_line(nil), do: nil

  defp url_line(url) do
    unless String.contains?(url, ["\r", "\n"]), do: "URL:" <> url
  end

  defp escape(text) do
    text
    |> String.replace("\\", "\\\\")
    |> String.replace(";", "\\;")
    |> String.replace(",", "\\,")
    |> String.replace(~r/\r\n|\n|\r/, "\\n")
  end

  # Lines longer than 75 octets are folded (RFC 5545, section 3.1). A
  # continuation line starts with a space that counts toward the 75 octets.
  defp fold(line), do: fold(line, 75)

  defp fold(line, max) when byte_size(line) <= max, do: line

  defp fold(line, max) do
    {head, rest} = split_at_bytes(line, max)
    head <> "\r\n " <> fold(rest, 74)
  end

  # Splits after as many whole characters (graphemes) as fit into `max` octets.
  # A character that is longer than a line is split between its code points, so
  # every part holds at least one code point and the folding always advances.
  defp split_at_bytes(line, max) do
    head =
      case take(String.graphemes(line), max, "") do
        "" -> take(String.codepoints(line), max, "")
        head -> head
      end

    {head, binary_part(line, byte_size(head), byte_size(line) - byte_size(head))}
  end

  defp take([part | rest], max, acc) do
    if byte_size(acc) + byte_size(part) <= max,
      do: take(rest, max, acc <> part),
      else: acc
  end

  defp take([], _max, acc), do: acc
end
