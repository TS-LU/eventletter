defmodule Keila.Polls.Ics do
  @moduledoc """
  Calendar file (RFC 5545) for the chosen date of a poll (ADR 0011), built
  with `Keila.Events.Ics`. The UID is stable per poll, so a calendar app
  moves the entry when a different date is chosen later.
  """

  alias Keila.Events.{Event, Ics}
  alias Keila.Polls.Poll

  @spec build(Poll.t()) :: String.t() | nil
  def build(%Poll{} = poll) do
    case Enum.find(poll.options, &(&1.id == poll.chosen_option_id)) do
      nil ->
        nil

      option ->
        stamp = poll.updated_at || DateTime.utc_now()

        Ics.build(%Event{
          id: "poll-#{poll.id}",
          version: DateTime.to_unix(stamp),
          updated_at: stamp,
          title: poll.title,
          location: poll.location,
          online_meeting_url: poll.online_meeting_url,
          language: poll.language,
          description: poll.description,
          time_zone: poll.time_zone,
          starts_at: option.starts_at,
          ends_at: option.ends_at,
          all_day: option.all_day,
          state: :published
        })
    end
  end

  @doc "File name of the calendar file."
  def filename, do: "date.ics"
end
