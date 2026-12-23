defmodule Keila.Polls.OpenAnswerLink do
  @moduledoc """
  Keeps the personal link of an answer to an open date poll out of the stored
  email, like `Keila.Polls.AnswerLink` for anonymous polls. The message holds a
  placeholder, and the link is put in when the email is sent, also on a later
  try.
  """
  import Ecto.Query

  alias Keila.Polls.{Open, OpenNotification, OpenResponse}
  alias Keila.Repo

  # Not a part of the placeholder of `Keila.Polls.AnswerLink`, nor the reverse
  @placeholder "https://open-answer-link.invalid/eventletter"

  @doc "The placeholder that stands for the link."
  @spec placeholder() :: String.t()
  def placeholder, do: @placeholder

  @doc """
  Puts the link into a message that is about to be sent. Messages without a
  placeholder are returned as they are. Returns an error when the answer of the
  message does not exist any more.
  """
  @spec fill(Keila.Mailings.Message.t()) ::
          {:ok, Keila.Mailings.Message.t()} | {:error, :recipient_changed}
  def fill(message) do
    if placeholder?(message.html_body) or placeholder?(message.text_body) do
      case response_of(message.id) do
        %OpenResponse{} = response ->
          url = Open.email_url(response)

          {:ok,
           %{
             message
             | html_body: put_link(message.html_body, url),
               text_body: put_link(message.text_body, url)
           }}

        nil ->
          {:error, :recipient_changed}
      end
    else
      {:ok, message}
    end
  end

  defp placeholder?(body), do: is_binary(body) and String.contains?(body, @placeholder)

  defp put_link(nil, _url), do: nil
  defp put_link(body, url), do: String.replace(body, @placeholder, url)

  defp response_of(message_id) do
    from(n in OpenNotification,
      join: r in OpenResponse,
      on: r.id == n.response_id,
      where: n.message_id == ^message_id,
      select: r
    )
    |> Repo.one()
  end
end
