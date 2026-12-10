defmodule KeilaWeb.EventEmailView do
  use KeilaWeb, :view

  import KeilaWeb.EventView, only: [format_when: 1, error_message: 1]

  def kind_label(:invitation), do: dgettext("eventletter", "Invitation")
  def kind_label(:update), do: dgettext("eventletter", "Update")
  def kind_label(:reminder), do: dgettext("eventletter", "Reminder")

  def width_label(:desktop), do: dgettext("eventletter", "Desktop")
  def width_label(:phone), do: dgettext("eventletter", "Phone")

  def frame_width(:phone), do: "max-width: 390px"
  def frame_width(:desktop), do: "max-width: 800px"
end
