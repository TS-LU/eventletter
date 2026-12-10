defmodule KeilaWeb.EventTypeView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  defdelegate reply_mode_options, to: KeilaWeb.EventView
  defdelegate reply_mode_label(mode), to: KeilaWeb.EventView
  defdelegate language_options, to: KeilaWeb.EventView
  defdelegate sender_options(senders), to: KeilaWeb.EventView
  defdelegate template_options(templates), to: KeilaWeb.EventView
end
