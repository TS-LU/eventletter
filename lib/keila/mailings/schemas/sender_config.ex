defmodule Keila.Mailings.Sender.Config do
  use Ecto.Schema
  alias Keila.Mailings.SenderAdapters
  alias Ecto.Changeset
  import Ecto.Changeset

  @type t :: %__MODULE__{}
  @adapter_names SenderAdapters.adapter_names() ++ SenderAdapters.shared_adapter_names()

  embedded_schema do
    field :type, :string
    field :rate_limit_per_hour, :integer
    field :rate_limit_per_minute, :integer
    field :rate_limit_per_second, :integer

    # Eventletter: these fields hold passwords and keys, so none is shown in logs
    SenderAdapters.schema_fields()
    |> Enum.each(fn {name, type} -> field(name, type, redact: true) end)
  end

  @spec changeset(Ecto.Changeset.data(), map()) :: Ecto.Changeset.t(t())
  def changeset(struct \\ %__MODULE__{}, params) do
    struct
    |> cast(params, [
      :type,
      :rate_limit_per_hour,
      :rate_limit_per_minute,
      :rate_limit_per_second
    ])
    |> validate_inclusion(:type, @adapter_names)
    # Eventletter: a limit of zero or less would stop the scheduler
    |> validate_number(:rate_limit_per_hour, greater_than: 0)
    |> validate_number(:rate_limit_per_minute, greater_than: 0)
    |> validate_number(:rate_limit_per_second, greater_than: 0)
    |> cast_sender_adapter(params)
  end

  defp cast_sender_adapter(changeset, params) do
    adapter =
      Changeset.get_field(changeset, :type)
      |> SenderAdapters.get_adapter()

    if adapter do
      adapter.changeset(changeset, params)
    else
      changeset
    end
  end
end
