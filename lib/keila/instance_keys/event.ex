defmodule Keila.InstanceKeys.Event do
  @moduledoc "One entry of the history of instance keys (ADR 0036)."

  use Ecto.Schema

  schema "instance_api_events" do
    field :token_id, :integer
    field :key_hint, :string
    field :action, :string
    field :detail, :string
    field :count, :integer, default: 1
    field :inserted_at, :utc_datetime
  end
end
