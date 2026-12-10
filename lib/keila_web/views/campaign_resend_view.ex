defmodule KeilaWeb.CampaignResendView do
  use KeilaWeb, :view

  @doc "Message for an error of `Keila.CampaignResends.send/4`."
  def error_message(:no_recipients),
    do: dgettext("eventletter", "Nobody to send to: everyone selected already got this campaign.")

  def error_message(:not_allowed),
    do:
      dgettext(
        "eventletter",
        "The campaign is still being sent. Try again when all emails are out."
      )

  def error_message(:insufficient_credits),
    do: dgettext("eventletter", "Not enough credits to send to more recipients.")

  def error_message(_),
    do: dgettext("eventletter", "The campaign could not be sent to more recipients.")

  @doc "Name and address of a contact for lists."
  def contact_line(contact) do
    name =
      [contact.first_name, contact.last_name] |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join(" ")

    if name == "", do: contact.email, else: "#{name} <#{contact.email}>"
  end
end
