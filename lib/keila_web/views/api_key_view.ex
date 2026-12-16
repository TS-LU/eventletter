defmodule KeilaWeb.ApiKeyView do
  use KeilaWeb, :view

  # Eventletter: what a key may do and until when (ADR 0034)
  def rights_label(token) do
    token |> Keila.Auth.ApiKeyRights.of() |> Enum.map_join(", ", &right_label/1)
  end

  defp right_label("read"), do: dgettext("eventletter", "Read")
  defp right_label("write"), do: dgettext("eventletter", "Create, change and delete")
  defp right_label("send"), do: dgettext("eventletter", "Send emails")

  def expiry_label(%{expires_at: %{year: 9999}}), do: dgettext("eventletter", "Never expires")

  def expiry_label(%{expires_at: expires_at}) do
    dgettext("eventletter", "Expires on %{date}", date: Calendar.strftime(expires_at, "%Y-%m-%d"))
  end
end
