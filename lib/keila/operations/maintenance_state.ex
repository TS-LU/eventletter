defmodule Keila.Operations.MaintenanceState do
  @moduledoc "The single row of `operations_maintenance`."

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :integer, autogenerate: false}
  schema "operations_maintenance" do
    field :enabled, :boolean, default: false
    field :message, :string
    field :retry_after_seconds, :integer, default: 600
    field :since, :utc_datetime
    field :set_by, :string
  end
end
