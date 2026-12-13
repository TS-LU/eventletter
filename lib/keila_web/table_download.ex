defmodule KeilaWeb.TableDownload do
  @moduledoc "Sends a table as a CSV or XLSX download that is not cached."
  use KeilaWeb, :controller

  @xlsx "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

  @doc """
  Sends the sheets. `name` says what the file is about, with the id of the
  item, never the name of a person. The date of the download is added.
  """
  @spec send_table(Plug.Conn.t(), String.t() | nil, String.t(), [Keila.Tables.sheet()]) ::
          Plug.Conn.t()
  def send_table(conn, "xlsx", name, sheets),
    do: send_download(conn, @xlsx, name, "xlsx", Keila.Tables.xlsx(sheets))

  def send_table(conn, _csv, name, sheets),
    do: send_download(conn, "text/csv", name, "csv", Keila.Tables.csv(sheets))

  @doc "Sends a file that is made for this download."
  @spec send_download(Plug.Conn.t(), String.t(), String.t(), String.t(), binary()) ::
          Plug.Conn.t()
  def send_download(conn, type, name, extension, body) do
    filename = "#{name}_#{Date.to_iso8601(Date.utc_today())}.#{extension}"

    conn
    |> put_resp_content_type(type)
    |> put_resp_header("content-disposition", ~s(attachment; filename="#{filename}"))
    |> put_resp_header("cache-control", "no-store")
    |> send_resp(200, body)
  end
end
