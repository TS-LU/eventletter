defmodule KeilaWeb.BackupController do
  @moduledoc """
  The page "Backups" for instance administrators. It shows when the last backup
  ran (ADR 0020) and hands out the encrypted copy of it (ADR 0024). Backups are
  made by `ops/backup.sh`.
  """
  use KeilaWeb, :controller
  require Logger
  alias Keila.{BackupDownload, Backups}
  alias KeilaWeb.StepUp

  plug :authorize

  def show(conn, _params), do: render_page(conn, 200, nil)

  def download(conn, params) do
    user = conn.assigns.current_user

    with {:ok, copy} <- BackupDownload.find_copy(),
         :ok <- confirm(user, params),
         :ok <- BackupDownload.register(user) do
      Logger.info("Encrypted backup downloaded by user #{user.id}")

      conn
      |> put_resp_header("cache-control", "no-store")
      |> send_download({:file, copy.path},
        filename: copy.name,
        content_type: "application/octet-stream"
      )
    else
      {:error, :step_up, message} ->
        render_page(conn, 400, message)

      {:error, :limit} ->
        render_page(conn, 429, nil)

      none when none in [:none, :not_configured] ->
        render_page(conn, 404, nil)
    end
  end

  defp confirm(user, params) do
    case StepUp.confirm(user, params["step_up"]) do
      :ok ->
        :ok

      {:error, _field, message} ->
        # Once too many attempts lock the check, nothing is written any more,
        # so that an open session cannot fill the log.
        if message != StepUp.locked_message(), do: BackupDownload.log_refused(user)
        {:error, :step_up, message}
    end
  end

  defp render_page(conn, http_status, step_up_error) do
    status = Backups.status()

    conn
    |> put_status(http_status)
    |> assign(:status, status)
    |> assign(:stale_after_hours, Backups.stale_after_hours())
    |> assign(:download, download_state(BackupDownload.find_copy(), status))
    |> assign(:limit_reached?, BackupDownload.limit_reached?())
    |> assign(:hourly_limit, BackupDownload.hourly_limit())
    |> assign(:keep_months, BackupDownload.keep_months())
    |> assign(:entries, BackupDownload.recent())
    |> assign(:step_up_error, step_up_error)
    |> put_meta(:title, dgettext("eventletter", "Backups"))
    |> render("show.html")
  end

  # Nothing is offered until the script has made a copy or says it could not.
  defp download_state({:ok, copy}, _status), do: {:ready, copy}
  defp download_state(:none, %{download_copy: :failed}), do: :missing
  defp download_state(_, _), do: :hidden

  defp authorize(conn, _) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
