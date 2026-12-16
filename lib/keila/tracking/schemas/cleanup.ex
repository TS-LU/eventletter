defmodule Keila.Tracking.Cleanup do
  @moduledoc """
  One run of the retention of a project: how many opens and clicks were reduced
  to sums (Eventletter). It names nobody.
  """
  use Ecto.Schema

  schema "tracking_cleanups" do
    field(:project_id, Keila.Projects.Project.Id)
    field(:opens, :integer)
    field(:clicks, :integer)
    field(:inserted_at, :utc_datetime)
  end
end
