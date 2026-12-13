defmodule Keila.EventsTestHelper do
  @moduledoc false
  import Keila.Factory

  alias Keila.Events

  @doc """
  Fills in the privacy settings that open registration needs (ADR 0032):
  who is responsible, the authority, and the answer to the question about the
  purpose of the organisation (`"organisation_purposes"`, none by default).
  """
  def privacy_ready!(project, attrs \\ %{}) do
    {:ok, settings} =
      Keila.Privacy.save(
        project.id,
        Map.merge(
          %{
            "data_controller" => "Example Club",
            "data_controller_address" => "1 Main Street, Example Town",
            "data_controller_email" => "privacy@example.org",
            "supervisory_authority" => "Example Data Protection Authority",
            "organisation_purposes" => []
          },
          attrs
        ),
        nil
      )

    settings
  end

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
