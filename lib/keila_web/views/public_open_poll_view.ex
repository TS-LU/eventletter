defmodule KeilaWeb.PublicOpenPollView do
  use KeilaWeb, :view

  import KeilaWeb.OpenPollPage

  @doc "Heading of a page that shows only a message."
  def message_title(:deleted), do: dgettext("polls", "Answer deleted")
  def message_title(:reported), do: dgettext("polls", "Answer deleted")
  def message_title(:unknown_link), do: dgettext("polls", "Link not valid")
  def message_title(:unavailable), do: dgettext("polls", "Not available")
  def message_title(:too_many), do: dgettext("polls", "Too many requests")
  def message_title(_message), do: dgettext("polls", "Your answer")

  @doc "Text of a page that shows only a message."
  def message_text(:deleted), do: dgettext("polls", "Your answer has been deleted.")

  def message_text(:reported),
    do:
      dgettext(
        "polls",
        "Thank you for telling us. The answer and your address have been deleted."
      )

  def message_text(:unknown_link),
    do: dgettext("polls", "This link is not valid. Please ask the person who gave it to you.")

  def message_text(:unavailable),
    do:
      dgettext(
        "polls",
        "This poll is not available at the moment. Please ask the person who gave you the link."
      )

  def message_text(:no_answer),
    do: dgettext("polls", "There is no answer for this link. It may have been deleted.")

  def message_text(:open_link_again),
    do:
      dgettext(
        "polls",
        "Please open your personal link again. If that does not help, allow cookies for this site."
      )

  def message_text(:too_many),
    do: dgettext("polls", "Please try again in a few minutes.")

  def message_text(:other_answer), do: error_text(:other_answer)
end
