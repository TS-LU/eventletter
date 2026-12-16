defmodule KeilaWeb.SendingHoldView do
  use KeilaWeb, :view

  def choices() do
    [
      {"keep_paused", dgettext("eventletter", "Let them wait"),
       dgettext(
         "eventletter",
         "Nothing is sent now. Each newsletter waits until someone sends it, gives it a new time or removes the time."
       )},
      {"send_missed", dgettext("eventletter", "Send them now"),
       dgettext("eventletter", "The newsletters that were due are sent right away.")},
      {"skip_missed", dgettext("eventletter", "Do not send them"),
       dgettext("eventletter", "Their time is removed and they are drafts again.")}
    ]
  end
end
