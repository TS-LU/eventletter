defmodule Keila.EventsTestHelper do
  @moduledoc false
  import Keila.Factory

  alias Keila.Events

  @doc "Creates a published opt-in event with the given number of invited contacts."
  def published_event!(project, n \\ 1, attrs \\ %{}) do
    sender = insert!(:mailings_sender, project_id: project.id)
    contacts = insert_n!(:contact, n, fn _ -> [project_id: project.id] end)

    starts_at =
      DateTime.utc_now() |> DateTime.add(48 * 3600, :second) |> DateTime.truncate(:second)

    {:ok, event} =
      Events.create_event(
        project.id,
        Map.merge(
          %{
            "title" => "Monthly meeting",
            "starts_at" => starts_at,
            "time_zone" => "Europe/Luxembourg",
            "reply_mode" => "opt_in",
            "sender_id" => sender.id,
            "location" => "Town hall"
          },
          attrs
        )
      )

    {:ok, _} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
    {:ok, _} = Events.send_invitations(event, :system)
    event = Events.get_event(event.id)
    {event, Events.get_event_participants(event)}
  end
end
