defmodule Keila.Operations.SendingState do
  @moduledoc "The single row of `operations_sending`."

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :integer, autogenerate: false}
  schema "operations_sending" do
    field :held, :boolean, default: false
    field :reason, :string
    field :since, :utc_datetime
    field :set_by, :string
    field :missed, :map, default: %{}
  end
end
