defmodule KeilaWeb.ApiEventView do
  @moduledoc "JSON for the event and event type API (ADR 0012)."
  use KeilaWeb, :view
  alias Keila.Pagination

  @type_properties [
    :id,
    :name,
    :reply_mode,
    :allow_maybe,
    :reply_deadline_hours,
    :language,
    :sender_id,
    :template_id,
    :signatur,
    :inserted_at,
    :updated_at
  ]

  @event_properties [
    :id,
    :type_id,
    :title,
    :description,
    :location,
    :external_url,
    :online_meeting_url,
    :meeting_point,
    :external_organiser,
    :invitation_text,
    :access_code,
    :access_code_in_emails,
    :signatur,
    :starts_at,
    :ends_at,
    :time_zone,
    :all_day,
    :reply_mode,
    :allow_maybe,
    :reply_deadline,
    :change_deadline,
    :capacity,
    :max_guests,
    :waitlist_enabled,
    :language,
    :sender_id,
    :template_id,
    :series_id,
    :occurrence_date,
    :state,
    :version,
    :invitations_sent_at,
    :cancelled_at,
    :inserted_at,
    :updated_at
  ]

  def render("event_types.json", %{event_types: %Pagination{} = page}),
    do: %{"meta" => meta(page), "data" => Enum.map(page.data, &Map.take(&1, @type_properties))}

  def render("event_type.json", %{event_type: type}),
    do: %{"data" => Map.take(type, @type_properties)}

  def render("events.json", %{events: %Pagination{} = page}),
    do: %{"meta" => meta(page), "data" => Enum.map(page.data, &Map.take(&1, @event_properties))}

  def render("event.json", %{event: event}),
    do: %{"data" => Map.take(event, @event_properties)}

  defp meta(page),
    do: %{"page" => page.page, "page_count" => page.page_count, "count" => page.count}
end
