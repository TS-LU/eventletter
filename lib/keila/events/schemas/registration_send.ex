defmodule Keila.Events.RegistrationSend do
  @moduledoc """
  A confirmation email of the open registration, kept for one day to count the
  limits (ADR 0031). It holds a hash of the address, not the address.
  """
  use Ecto.Schema

  schema "events_registration_sends" do
    field(:project_id, Keila.Projects.Project.Id)
    field(:event_id, Keila.Events.Event.Id)
    field(:email_hash, :binary)
    field(:inserted_at, :utc_datetime)
  end
end
