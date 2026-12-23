defmodule KeilaWeb.PollAnswersController do
  @moduledoc """
  What organisers do with the link and the answers of an open date poll: replace
  the link and delete one answer or all of them. Each has a page that asks first,
  so that it works without a script and opening the address changes nothing.

  All actions need the permission `:manage` (see
  `KeilaWeb.EventletterPermissions`). Deleting works as long as answers are
  stored, whatever the state of the poll.
  """
  use KeilaWeb, :controller

  alias Keila.Polls
  alias Keila.Polls.History
  alias Keila.Polls.Open
  alias KeilaWeb.PollView

  plug :put_view, PollView
  plug :authorize
  plug :put_no_store

  def confirm_link(conn, _params) do
    if Open.ended?(conn.assigns.poll),
      do: refuse(conn, :poll_closed),
      else: confirm(conn, :link)
  end

  def renew_link(conn, _params) do
    if Open.ended?(conn.assigns.poll) do
      refuse(conn, :poll_closed)
    else
      poll = conn.assigns.poll
      result = Open.renew_public_key(poll)

      with {:ok, _} <- result,
           do: History.record(poll, {:user, conn.assigns.current_user.id}, "link_renewed")

      finish(result, conn, dgettext("polls", "There is a new link. The old one no longer works."))
    end
  end

  def confirm_delete(conn, %{"response_id" => id}) do
    case Open.get_response(conn.assigns.poll, id) do
      nil -> refuse(conn, :answer_gone)
      response -> conn |> assign(:response, response) |> confirm(:answer)
    end
  end

  def delete(conn, %{"response_id" => id}) do
    case Open.delete_response(conn.assigns.poll, id) do
      {:error, :not_found} -> refuse(conn, :answer_gone)
      result -> finish(result, conn, dgettext("polls", "The answer has been deleted."))
    end
  end

  def confirm_delete_all(conn, _params) do
    case length(Open.list_responses(conn.assigns.poll)) do
      0 -> refuse(conn, :answer_gone)
      count -> conn |> assign(:count, count) |> confirm(:all)
    end
  end

  def delete_all(conn, _params) do
    case Open.delete_all_responses(conn.assigns.poll) do
      {:ok, count} ->
        finish(
          :ok,
          conn,
          dngettext(
            "polls",
            "%{count} answer has been deleted.",
            "%{count} answers have been deleted.",
            count
          )
        )

      error ->
        finish(error, conn, nil)
    end
  end

  defp confirm(conn, question) do
    conn
    |> assign(:question, question)
    |> assign(:back, back(conn))
    |> put_meta(:title, conn.assigns.poll.title)
    |> render("open_confirm.html")
  end

  defp finish({:error, reason}, conn, _message), do: refuse(conn, reason)

  defp finish(_ok, conn, message) do
    conn |> put_flash(:info, message) |> redirect(to: back(conn))
  end

  defp refuse(conn, reason) do
    conn |> put_flash(:error, PollView.error_message(reason)) |> redirect(to: back(conn))
  end

  # Back to the same page of the list of answers.
  defp back(conn) do
    query =
      case Integer.parse(to_string_param(conn.params["page"])) do
        {page, ""} when page > 1 -> [page: page]
        _ -> []
      end

    Routes.poll_path(conn, :show, conn.assigns.current_project.id, conn.assigns.poll.id, query)
  end

  defp to_string_param(value) when is_binary(value), do: value
  defp to_string_param(_value), do: ""

  defp authorize(conn, _opts) do
    poll = Polls.get_project_poll(conn.assigns.current_project.id, conn.path_params["id"])
    settings = poll && Open.settings(poll)

    if settings,
      do: conn |> assign(:poll, poll) |> assign(:settings, settings),
      else: raise(KeilaWeb.NotFoundError)
  end

  # The pages name people, so the browser keeps no copy.
  defp put_no_store(conn, _opts), do: put_resp_header(conn, "cache-control", "no-store")
end
