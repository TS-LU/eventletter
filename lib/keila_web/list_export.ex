defmodule KeilaWeb.ListExport do
  @moduledoc """
  Guard of downloads with lists of people (ADR 0025): the project must allow
  them, a purpose must be chosen and the download is written down. Who may
  download is checked by the controller.
  """
  use KeilaWeb, :controller

  alias Keila.Exports

  @doc "Runs `send_file` when the list may be exported, otherwise goes back."
  @spec run(
          Plug.Conn.t(),
          map(),
          String.t(),
          String.t(),
          String.t() | nil,
          (Plug.Conn.t() -> Plug.Conn.t())
        ) :: Plug.Conn.t()
  def run(conn, params, back, subject, subject_id, send_file) do
    project = conn.assigns.current_project
    purpose = params["purpose"]

    cond do
      not Exports.lists?(project.id) ->
        refuse(
          conn,
          back,
          dgettext("eventletter", "This project does not export lists of people.")
        )

      purpose not in Exports.purposes() ->
        refuse(conn, back, dgettext("eventletter", "Please choose what the list is for."))

      true ->
        Exports.log_export(project.id, conn.assigns.current_user, %{
          subject: subject,
          subject_id: subject_id && to_string(subject_id),
          purpose: purpose
        })

        send_file.(conn)
    end
  end

  defp refuse(conn, back, message) do
    conn
    |> put_flash(:error, message)
    |> redirect(to: back)
  end
end
