defmodule Keila.Trash.Entry do
  @moduledoc """
  A deleted item in the trash of a project.

  `snapshot` holds the database rows of the item and of its dependent rows as
  `%{"tables" => [%{"table" => name, "rows" => [row]}]}`, in the order in
  which they are inserted again on restore.
  """
  use Keila.Schema, prefix: "tr"

  @kinds [:contact, :campaign, :event, :poll]

  schema "trash_entries" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    field(:kind, Ecto.Enum, values: @kinds)
    field(:item_id, :integer)
    field(:label, :string)
    field(:snapshot, :map)
    field(:deleted_at, :utc_datetime)
    field(:expires_at, :utc_datetime)
  end

  @spec kinds() :: [atom()]
  def kinds, do: @kinds
end
