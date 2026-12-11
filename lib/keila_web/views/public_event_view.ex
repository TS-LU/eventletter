defmodule KeilaWeb.PublicEventView do
  use KeilaWeb, :view

  alias Keila.Events.Emails

  def format_when(event), do: Emails.format_when(event)

  def reply_label(:pending), do: dgettext("events", "No reply yet")
  def reply_label(:planned), do: dgettext("events", "Planned (you have not declined)")
  def reply_label(:accepted), do: dgettext("events", "Attending")
  def reply_label(:declined), do: dgettext("events", "Not attending")
  def reply_label(:maybe), do: dgettext("events", "Maybe")
  def reply_label(:waitlisted), do: dgettext("events", "On the waiting list")
  def reply_label(:cancelled_by_organiser), do: dgettext("events", "Invitation withdrawn")

  def error_message(:event_closed),
    do: dgettext("events", "This event no longer accepts replies.")

  def error_message(:deadline_passed), do: dgettext("events", "The reply deadline has passed.")

  def error_message(:change_deadline_passed),
    do: dgettext("events", "Replies can no longer be changed.")

  def error_message(:full), do: dgettext("events", "Sorry, this event is full.")
  def error_message(:removed), do: dgettext("events", "This invitation has been withdrawn.")

  def error_message(:other_person),
    do:
      dgettext(
        "events",
        "This page was opened for another invitation in the meantime, or it is too old. Nothing was saved. Please check the reply below and choose again."
      )

  def error_message(:no_reply_possible),
    do: dgettext("events", "This event does not need a reply.")

  def error_message(_), do: dgettext("events", "Your reply could not be saved.")

  def can_reply?(event), do: event.state == :published and event.reply_mode != :info

  @doc "Why the reply buttons are hidden, shown instead of them."
  def blocker_message(reason)
      when reason in [:deadline_passed, :change_deadline_passed, :removed],
      do: error_message(reason)

  def blocker_message(_reason), do: nil
end
