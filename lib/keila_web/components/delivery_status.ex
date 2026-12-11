defmodule KeilaWeb.DeliveryStatus do
  @moduledoc """
  Delivery status of a participant's emails in the participant lists of
  events and date polls (see `Keila.Delivery`).
  """
  use Phoenix.Component
  use KeilaWeb.Gettext

  attr :status, :atom, required: true
  attr :marked, :boolean, default: false

  @doc "The status as a short label."
  def label(assigns) do
    ~H"""
    <span
      class={["text-sm", @status == :failed && "text-red-300 font-medium"]}
      data-delivery={@status}
    >
      {text(@status, @marked)}
    </span>
    """
  end

  @doc "The status as text."
  def text(:sent, _marked), do: dgettext("eventletter", "Sent")
  def text(:pending, _marked), do: dgettext("eventletter", "Waiting")
  def text(:failed, true), do: dgettext("eventletter", "Did not arrive (marked)")
  def text(:failed, _marked), do: dgettext("eventletter", "Failed")
  def text(_status, _marked), do: "–"
end
