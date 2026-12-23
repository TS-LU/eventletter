defmodule KeilaWeb.ProjectView do
  use KeilaWeb, :view

  # Eventletter: the start page of a project (_eventletter_home.html.heex)

  @doc "The usual tasks of a project, each leading to its page for a new one."
  def tasks(conn, project_id) do
    [
      %{
        icon: :at_symbol,
        title: dgettext("eventletter", "Write a newsletter"),
        detail: dgettext("eventletter", "New campaign"),
        href: Routes.campaign_path(conn, :new, project_id)
      },
      %{
        icon: :calendar,
        title: dgettext("eventletter", "Send an invitation"),
        detail: dgettext("eventletter", "New event"),
        href: Routes.event_path(conn, :new, project_id)
      },
      %{
        icon: :chart_bar,
        title: dgettext("polls", "Polls"),
        detail: dgettext("eventletter", "New poll"),
        href: Routes.poll_path(conn, :new, project_id)
      }
    ]
  end

  @doc """
  When an event of today starts, in its time zone: the time, "All day", or the
  date for an event that began on an earlier day.
  """
  def today_time(%{starts_at: starts_at, time_zone: time_zone} = event, now \\ DateTime.utc_now()) do
    {starts, now} = {local(starts_at, time_zone), local(now, time_zone)}

    cond do
      DateTime.to_date(starts) != DateTime.to_date(now) -> Calendar.strftime(starts, "%d.%m.")
      event.all_day -> dgettext("eventletter", "All day")
      true -> Calendar.strftime(starts, "%H:%M")
    end
  end

  defp local(datetime, time_zone) do
    case DateTime.shift_zone(datetime, time_zone) do
      {:ok, local} -> local
      {:error, _} -> datetime
    end
  end

  @doc "The page an entry of the activity list leads to."
  def activity_path(conn, project_id, %{kind: :campaign_sent, id: id}),
    do: Routes.campaign_path(conn, :stats, project_id, id)

  def activity_path(conn, project_id, %{kind: :event_reply, id: id}),
    do: Routes.event_path(conn, :show, project_id, id)

  def activity_path(conn, project_id, %{kind: :poll_answers, id: id}),
    do: Routes.poll_path(conn, :show, project_id, id)

  @doc "One entry of the activity list in words."
  def activity_text(%{kind: :campaign_sent, subject: subject}),
    do: dgettext("eventletter", "Campaign “%{subject}” sent", subject: subject || "")

  def activity_text(%{kind: :event_reply, state: state, name: name, title: title}) do
    bindings = [name: name, title: title]

    case state do
      :accepted -> dgettext("eventletter", "%{name} accepted “%{title}”", bindings)
      :declined -> dgettext("eventletter", "%{name} declined “%{title}”", bindings)
      _ -> dgettext("eventletter", "%{name} replied to “%{title}”", bindings)
    end
  end

  def activity_text(%{kind: :poll_answers, title: title, count: count}) do
    dngettext(
      "eventletter",
      "Poll “%{title}”: 1 answer",
      "Poll “%{title}”: %{count} answers",
      count,
      title: title
    )
  end
end
