defmodule KeilaWeb.EventAssistantView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  import KeilaWeb.AssistantView, only: [progress: 1]

  import KeilaWeb.EventView,
    only: [
      days_value: 2,
      language_options: 0,
      local_value: 2,
      reply_mode_options: 0,
      sender_options: 1,
      template_options: 1,
      time_zone_options: 0,
      type_options: 1
    ]

  @doc "The steps for the progress bar. Without a draft only the first is open."
  def steps(conn, event) do
    for {key, label} <- [
          {"basics", dgettext("eventletter", "What and when")},
          {"replies", dgettext("eventletter", "Replies")},
          {"invitation", dgettext("eventletter", "Invitation")},
          {"review", dgettext("eventletter", "Check")}
        ] do
      path =
        event && Routes.event_assistant_path(conn, :show, event.project_id, event.id, key)

      {key, label, path}
    end
  end

  @doc "The full form of the event."
  def full_form_path(conn, event),
    do: Routes.event_path(conn, :edit, event.project_id, event.id)
end
