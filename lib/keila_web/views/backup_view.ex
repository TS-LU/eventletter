defmodule KeilaWeb.BackupView do
  use KeilaWeb, :view

  @doc "Size of a file as text, such as `12.4 MB`."
  def size(nil), do: "–"
  def size(bytes) when bytes < 1024, do: "#{bytes} B"

  def size(bytes) do
    {value, unit} =
      cond do
        bytes < 1024 * 1024 -> {bytes / 1024, "KB"}
        bytes < 1024 * 1024 * 1024 -> {bytes / (1024 * 1024), "MB"}
        true -> {bytes / (1024 * 1024 * 1024), "GB"}
      end

    "#{:erlang.float_to_binary(value, decimals: 1)} #{unit}"
  end

  def state_title(:ok), do: dgettext("eventletter", "The last backup worked")
  def state_title(:stale), do: dgettext("eventletter", "The last backup is too old")
  def state_title(:failed), do: dgettext("eventletter", "The last backup failed")
  def state_title(:unknown), do: dgettext("eventletter", "No backup found yet")
  def state_title(:not_configured), do: dgettext("eventletter", "Backups are not set up")

  def state_class(:ok), do: "border-emerald-500"
  def state_class(:unknown), do: "border-gray-500"
  def state_class(:not_configured), do: "border-gray-500"
  def state_class(_), do: "border-red-500"

  @doc "Result of an entry of the download log as text."
  def result_title("downloaded"), do: dgettext("eventletter", "downloaded")
  def result_title("refused"), do: dgettext("eventletter", "refused: wrong password or code")
  def result_title("limited"), do: dgettext("eventletter", "refused: hourly limit")
  def result_title(other), do: other
end
