defmodule KeilaWeb.NoticeView do
  use KeilaWeb, :view

  @doc "Who acknowledged the notice, and when."
  @spec taken_note(Keila.Notices.Acknowledgement.t()) :: String.t()
  def taken_note(acknowledgement) do
    dgettext("eventletter", "Taken note of on %{date} by %{email}.",
      date: Calendar.strftime(acknowledgement.inserted_at, "%Y-%m-%d"),
      email: acknowledgement.user_email || "-"
    )
  end
end
