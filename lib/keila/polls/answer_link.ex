defmodule Keila.Polls.AnswerLink do
  @moduledoc """
  Keeps the personal answer link of an anonymous poll out of the database.

  Whoever has the link sees the answers of its person, so a stored email of an
  anonymous poll only holds a placeholder with the link version. The link is
  put back when the email is sent, also on a later try. A link that was
  revoked in the meantime stays revoked.
  """
  import Ecto.Query

  alias Keila.Polls
  alias Keila.Polls.{Notification, Participant, Poll}
  alias Keila.Repo

  @prefix "https://answer-link.invalid/eventletter/"
  @placeholder ~r{https://answer-link\.invalid/eventletter/(\d+)}

  @doc "The placeholder that stands for the link of `link_version`."
  @spec placeholder(integer()) :: String.t()
  def placeholder(link_version), do: @prefix <> Integer.to_string(link_version)

  @doc "Replaces the link in the content of an email of an anonymous poll."
  @spec hide(struct(), Poll.t(), Participant.t()) :: struct()
  def hide(content, %Poll{anonymous: true}, %Participant{} = participant) do
    url = Polls.answer_url(participant)
    hidden = &String.replace(&1, url, placeholder(participant.link_version))

    %{
      content
      | html_body: hidden.(content.html_body),
        html_content: hidden.(content.html_content),
        html_slots: Map.new(content.html_slots, fn {slot, html} -> {slot, hidden.(html)} end),
        text_body: hidden.(content.text_body)
    }
  end

  def hide(content, %Poll{}, _participant), do: content

  @doc """
  Puts the link back into a message that is about to be sent. Messages without
  a placeholder are returned as they are. Returns an error when the person of
  the message does not exist any more.
  """
  @spec fill(Keila.Mailings.Message.t()) ::
          {:ok, Keila.Mailings.Message.t()} | {:error, :recipient_changed}
  def fill(message) do
    if placeholder?(message.html_body) or placeholder?(message.text_body) do
      case participant_of(message.id) do
        %Participant{} = participant ->
          {:ok,
           %{
             message
             | html_body: put_link(message.html_body, participant),
               text_body: put_link(message.text_body, participant)
           }}

        nil ->
          {:error, :recipient_changed}
      end
    else
      {:ok, message}
    end
  end

  defp placeholder?(body), do: is_binary(body) and String.contains?(body, @prefix)

  defp put_link(nil, _participant), do: nil

  defp put_link(body, participant) do
    Regex.replace(@placeholder, body, fn _all, version ->
      Polls.answer_url(%{participant | link_version: String.to_integer(version)})
    end)
  end

  # Only poll emails can carry the placeholder of their own person.
  defp participant_of(message_id) do
    from(n in Notification,
      join: p in Participant,
      on: p.id == n.participant_id,
      where: n.message_id == ^message_id,
      select: p
    )
    |> Repo.one()
  end
end
