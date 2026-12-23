defmodule KeilaWeb.PollHistoryComponents do
  @moduledoc """
  The change history at the end of the page of a poll (Eventletter, see
  `Keila.Polls.History`). Names are shown to members who may edit; others see
  that the organisers made the change.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend
  import KeilaWeb.DateTimeHelpers, only: [local_datetime_tag: 1]

  alias KeilaWeb.EventletterPermissions

  attr :conn, :any, required: true
  attr :poll, :any, required: true
  attr :history, :any, required: true, doc: "the result of `Keila.Polls.History.list/1`"
  attr :since, :any, required: true

  def history(assigns) do
    {entries, more?} = assigns.history

    assigns =
      assign(assigns,
        entries: entries,
        more?: more?,
        names?: EventletterPermissions.may?(assigns.conn, :edit)
      )

    ~H"""
    <section :if={@entries != [] or @names?} id="poll-history">
      <details>
        <summary class="cursor-pointer py-2.5">
          <h2 class="inline text-xl">{dgettext("eventletter", "Change history")}</h2>
        </summary>
        <div class="flex flex-col gap-3 pt-2 text-sm">
          <ul :if={@entries != []} class="flex flex-col gap-3">
            <li :for={entry <- @entries} class="flex flex-col">
              <span class="break-words">{what(entry, @poll)}</span>
              <span class="text-gray-400 [overflow-wrap:anywhere]">
                {local_datetime_tag(entry.inserted_at)} · {who(entry, @names?)}
              </span>
            </li>
          </ul>
          <p :if={@entries == []}>{dgettext("eventletter", "No changes yet.")}</p>
          <p :if={@more?} class="text-gray-400">
            {dgettext("polls", "Older entries are not shown.")}
          </p>
          <p class="text-gray-400">
            <span :if={@since}>
              {dgettext("polls", "Changes are recorded since %{date}.",
                date: Calendar.strftime(@since, "%d.%m.%Y")
              )}
            </span>
            {dgettext("polls", "Entries are deleted after 12 months.")}
          </p>
        </div>
      </details>
    </section>
    """
  end

  defp who(_entry, false), do: dgettext("eventletter", "by an organiser")
  defp who(%{user: nil}, true), do: dgettext("polls", "deleted account")

  defp who(%{user: user}, true) do
    case [user.given_name, user.family_name] |> Enum.reject(&(&1 in [nil, ""])) do
      [] -> user.email
      parts -> Enum.join(parts, " ")
    end
  end

  @doc false
  def what(%{action: "created"}, _poll), do: dgettext("polls", "Poll created")
  def what(%{action: "opened"}, _poll), do: dgettext("polls", "Opened for answers")
  def what(%{action: "closed"}, _poll), do: dgettext("polls", "Poll closed")
  def what(%{action: "archived"}, _poll), do: dgettext("polls", "Poll archived")
  def what(%{action: "reminder_sent"}, _poll), do: dgettext("polls", "Reminder sent")
  def what(%{action: "link_renewed"}, _poll), do: dgettext("polls", "New public link")

  def what(%{action: "event_created"}, _poll),
    do: dgettext("polls", "Event created from the poll")

  def what(%{action: "invitee_removed"}, _poll),
    do: dgettext("polls", "One person removed from the list")

  def what(%{action: "invitees_added", details: %{"count" => count}}, _poll),
    do:
      dngettext(
        "polls",
        "%{count} person added to the list",
        "%{count} people added to the list",
        count
      )

  def what(%{action: "invitations_sent", details: %{"count" => count}}, _poll),
    do:
      dngettext(
        "polls",
        "Invitation sent to %{count} person",
        "Invitation sent to %{count} people",
        count
      )

  def what(%{action: "date_fixed", details: %{"informed" => 0}}, _poll),
    do: dgettext("polls", "Date chosen")

  def what(%{action: "date_fixed", details: %{"informed" => count}}, _poll),
    do:
      dngettext(
        "polls",
        "Date chosen, %{count} person informed by email",
        "Date chosen, %{count} people informed by email",
        count
      )

  def what(%{action: "edited", details: details}, poll) do
    parts =
      Enum.map(details["fields"], &field_label/1) ++
        options_parts(poll.kind, details)

    dgettext("polls", "Changed: %{what}", what: Enum.join(parts, ", "))
  end

  # An action of another version
  def what(%{action: action}, _poll), do: action

  defp options_parts(kind, details) do
    for {key, count} <- [
          {:added, details["added"]},
          {:removed, details["removed"]},
          {:changed, details["changed"]}
        ],
        count > 0 do
      option_part(kind == :date, key, count)
    end
  end

  defp option_part(true, :added, count),
    do: dngettext("polls", "%{count} date added", "%{count} dates added", count)

  defp option_part(true, :removed, count),
    do: dngettext("polls", "%{count} date removed", "%{count} dates removed", count)

  defp option_part(true, :changed, count),
    do: dngettext("polls", "%{count} date changed", "%{count} dates changed", count)

  defp option_part(false, :added, count),
    do: dngettext("polls", "%{count} option added", "%{count} options added", count)

  defp option_part(false, :removed, count),
    do: dngettext("polls", "%{count} option removed", "%{count} options removed", count)

  defp option_part(false, :changed, count),
    do: dngettext("polls", "%{count} option changed", "%{count} options changed", count)

  defp field_label("title"), do: dgettext("polls", "Title")
  defp field_label("description"), do: dgettext("polls", "Description")
  defp field_label("location"), do: dgettext("polls", "Location")
  defp field_label("online_meeting_url"), do: dgettext("polls", "Online meeting link")
  defp field_label("closes_at"), do: dgettext("polls", "Deadline for answers")
  defp field_label("time_zone"), do: dgettext("polls", "Time zone")
  defp field_label("language"), do: dgettext("polls", "Language of emails")
  defp field_label("signatur"), do: dgettext("polls", "Signature")
  defp field_label("anonymous"), do: dgettext("polls", "Anonymity")
  defp field_label("show_names"), do: dgettext("polls", "Visibility of names")
  defp field_label("reminders_enabled"), do: dgettext("polls", "Reminders")
  defp field_label("allow_remarks"), do: dgettext("polls", "Remarks")
  defp field_label("allow_maybe"), do: dgettext("polls", "“If need be” as an answer")
  defp field_label("notify_organizers"), do: dgettext("polls", "Email to the organisers")
  defp field_label("max_choices"), do: dgettext("polls", "Number of choices")
  defp field_label("results_hidden"), do: dgettext("polls", "Visibility of results")
  defp field_label("sender_id"), do: dgettext("polls", "Sender")
  defp field_label("template_id"), do: dgettext("polls", "Email template")
  defp field_label("event_id"), do: dgettext("polls", "Event")
  defp field_label("audience"), do: dgettext("polls", "Who can answer")
  defp field_label("show_totals"), do: dgettext("polls", "Numbers for others")

  defp field_label("retention_days"),
    do: dgettext("polls", "Time until answers are deleted")

  defp field_label("retention_reason"), do: dgettext("polls", "Reason for the longer time")
  defp field_label("max_responses"), do: dgettext("polls", "Maximum number of answers")

  defp field_label("sensitive_answer"),
    do: dgettext("polls", "Question about sensitive information")

  defp field_label(other), do: other
end
