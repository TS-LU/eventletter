defmodule KeilaWeb.InstanceKeyView do
  use KeilaWeb, :view

  def right_label("status"), do: dgettext("eventletter", "State of the instance")
  def right_label("metrics"), do: dgettext("eventletter", "Numbers (without personal data)")
  def right_label("sending"), do: dgettext("eventletter", "Stop and resume sending")
  def right_label("maintenance"), do: dgettext("eventletter", "Maintenance mode")

  def rights_label(token),
    do: Enum.map_join(token.data["rights"] || [], ", ", &right_label/1)

  def origin_label(%{user_id: nil}), do: dgettext("eventletter", "Command line")
  def origin_label(%{user: %{email: email}}), do: email

  def error_message(:name), do: dgettext("eventletter", "Give a name of 3 to 60 characters.")
  def error_message(:rights), do: dgettext("eventletter", "Choose at least one right.")
  def error_message(:days), do: dgettext("eventletter", "Choose how long the key is valid.")

  def error_message(:allowed_cidrs),
    do: dgettext("eventletter", "An address range is not valid. Example: 192.0.2.0/24")

  def action_label("created"), do: dgettext("eventletter", "Key created")
  def action_label("revoked"), do: dgettext("eventletter", "Key revoked")
  def action_label("expired"), do: dgettext("eventletter", "Expired key used")
  def action_label("refused"), do: dgettext("eventletter", "Refused requests")
  def action_label("sending_held"), do: dgettext("eventletter", "Sending held")
  def action_label("sending_released"), do: dgettext("eventletter", "Sending released")
  def action_label("maintenance_on"), do: dgettext("eventletter", "Maintenance started")
  def action_label("maintenance_off"), do: dgettext("eventletter", "Maintenance ended")
  def action_label(other), do: other

  def last_used(%{data: %{"last_used_at" => value}}) do
    {:ok, at, _} = DateTime.from_iso8601(value)
    at
  end

  def last_used(_token), do: nil
end
