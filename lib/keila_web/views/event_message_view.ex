defmodule KeilaWeb.EventMessageView do
  use KeilaWeb, :view

  alias Keila.Events.SendCheck

  def group_label(:accepted), do: dgettext("eventletter", "Everyone who is coming")
  def group_label(:open), do: dgettext("eventletter", "Everyone without a reply")
  def group_label(:not_declined), do: dgettext("eventletter", "Everyone who has not declined")
  def group_label(:declined), do: dgettext("eventletter", "Everyone who declined")

  def count_text(count),
    do:
      dngettext(
        "eventletter",
        "The message goes to %{count} person.",
        "The message goes to %{count} people.",
        count
      )

  def check_text(%SendCheck.Check{key: :published, result: :ok}, _event),
    do: dgettext("eventletter", "The invitations have been sent.")

  def check_text(%SendCheck.Check{key: :published}, _event),
    do:
      dgettext(
        "eventletter",
        "Messages can only be sent for events whose invitations went out and that are not cancelled."
      )

  def check_text(%SendCheck.Check{key: :attachments, result: :ok}, _event),
    do: dgettext("eventletter", "No file is missing.")

  def check_text(%SendCheck.Check{key: :attachments}, _event),
    do: dgettext("eventletter", "The text mentions an attachment, but no PDF is added.")

  def check_text(check, event), do: KeilaWeb.EventSendView.check_text(check, event)

  defdelegate result_icon(result), to: KeilaWeb.EventSendView
  defdelegate result_class(result), to: KeilaWeb.EventSendView
  defdelegate language_name(code), to: KeilaWeb.EventSendView
end
