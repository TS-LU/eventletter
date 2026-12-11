defmodule KeilaWeb.CampaignStatsView do
  use KeilaWeb, :view

  @spec period_label(String.t()) :: String.t()
  def period_label("30d"), do: dgettext("eventletter", "Last 30 days")
  def period_label("12m"), do: dgettext("eventletter", "Last 12 months")
  def period_label("all"), do: dgettext("eventletter", "All time")

  @spec percent(float() | nil) :: String.t()
  def percent(nil), do: "–"
  def percent(rate), do: "#{:erlang.float_to_binary(rate * 1.0, decimals: 1)} %"
end
