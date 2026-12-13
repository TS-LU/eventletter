defmodule Keila.Polls.OptionText do
  @moduledoc """
  How an option of a poll reads, in the current Gettext locale: the date, the
  text of a choice, the answer of a vote or a shift with its time.
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Events.Emails
  alias Keila.Polls.{Option, Poll}

  @spec text(Option.t(), Poll.t()) :: String.t()
  def text(%Option{label: label}, %Poll{kind: :vote}), do: vote(label)
  def text(%Option{label: label}, %Poll{kind: :choice}), do: label

  def text(%Option{} = option, %Poll{kind: :helpers} = poll),
    do: "#{option.label} (#{span(option, poll)})"

  def text(%Option{} = option, %Poll{} = poll), do: span(option, poll)

  defp span(option, poll),
    do: Emails.format_span(option.starts_at, option.ends_at, option.all_day, poll.time_zone)

  defp vote("yes"), do: dgettext("polls", "Yes")
  defp vote("no"), do: dgettext("polls", "No")
  defp vote("abstain"), do: dgettext("polls", "Abstain")
  defp vote(other), do: other
end
