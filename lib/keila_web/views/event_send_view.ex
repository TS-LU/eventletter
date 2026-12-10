defmodule KeilaWeb.EventSendView do
  use KeilaWeb, :view

  import KeilaWeb.EventView, only: [format_when: 1]

  alias Keila.Events.SendCheck

  def title(:invitation), do: dgettext("eventletter", "Send invitations")
  def title(:update), do: dgettext("eventletter", "Send update")
  def title(:reminder), do: dgettext("eventletter", "Remind now")

  def count_text(:invitation, count),
    do:
      dngettext(
        "eventletter",
        "The invitation goes to %{count} person.",
        "The invitation goes to %{count} people.",
        count
      )

  def count_text(:update, count),
    do:
      dngettext(
        "eventletter",
        "The update goes to %{count} person.",
        "The update goes to %{count} people.",
        count
      )

  def count_text(:reminder, count),
    do:
      dngettext(
        "eventletter",
        "The reminder goes to %{count} person without a reply.",
        "The reminder goes to %{count} people without a reply.",
        count
      )

  def check_text(%SendCheck.Check{key: :recipients, result: :ok}, _event),
    do: dgettext("eventletter", "There are recipients.")

  def check_text(%SendCheck.Check{key: :recipients}, _event),
    do: dgettext("eventletter", "Nobody is waiting for this email. Add invitees first.")

  def check_text(%SendCheck.Check{key: :sender, result: :ok}, _event),
    do: dgettext("eventletter", "A sender is set.")

  def check_text(%SendCheck.Check{key: :sender}, _event),
    do: dgettext("eventletter", "No sender is set. Choose one in the event form.")

  def check_text(%SendCheck.Check{key: :start_in_future, result: :ok}, _event),
    do: dgettext("eventletter", "The event starts in the future.")

  def check_text(%SendCheck.Check{key: :start_in_future}, _event),
    do: dgettext("eventletter", "The start of the event has passed. Check the date.")

  def check_text(%SendCheck.Check{key: :weekday}, event),
    do:
      dgettext("eventletter", "Date with weekday: %{when}. Is the weekday right?",
        when: format_when(event)
      )

  def check_text(%SendCheck.Check{key: :deadlines, result: :ok}, _event),
    do: dgettext("eventletter", "The deadlines are before the start.")

  def check_text(%SendCheck.Check{key: :deadlines}, _event),
    do: dgettext("eventletter", "A deadline is after the start. Check the deadlines.")

  def check_text(%SendCheck.Check{key: :attachments, result: :ok}, _event),
    do: dgettext("eventletter", "No file is missing.")

  def check_text(%SendCheck.Check{key: :attachments}, _event),
    do:
      dgettext(
        "eventletter",
        "The text mentions an attachment, but no file is attached."
      )

  def result_icon(:ok), do: "✓"
  def result_icon(:warning), do: "!"
  def result_icon(:error), do: "✗"

  def result_class(:ok), do: "text-emerald-400"
  def result_class(:warning), do: "text-amber-400"
  def result_class(:error), do: "text-red-400"

  def language_name(nil), do: "English"
  def language_name(""), do: "English"

  def language_name(code) do
    Enum.find_value(KeilaWeb.EventView.language_options(), code, fn {label, value} ->
      if value == code, do: label
    end)
  end

  def send_action(:invitation), do: :send_invitations
  def send_action(:update), do: :send_updates
  def send_action(:reminder), do: :remind_now
end
