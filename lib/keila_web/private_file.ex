defmodule KeilaWeb.PrivateFile do
  @moduledoc """
  Sends a stored file (`Keila.Events.Attachment`) as a download with safe
  headers: its own content type, `X-Content-Type-Options: nosniff`, an
  `attachment` disposition with an ASCII and a UTF-8 file name, and
  `Cache-Control: private, no-store`.
  """
  import Plug.Conn

  @spec send_download(Plug.Conn.t(), Keila.Events.Attachment.t()) :: Plug.Conn.t()
  def send_download(conn, attachment) do
    conn
    |> put_resp_content_type(attachment.content_type, nil)
    |> put_resp_header("content-disposition", content_disposition(attachment.filename))
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("cache-control", "private, no-store")
    |> send_resp(200, attachment.data)
  end

  @doc false
  def content_disposition(filename) do
    ascii = String.replace(filename, ~r/[^A-Za-z0-9._ -]/, "_")
    utf8 = URI.encode(filename, &URI.char_unreserved?/1)
    ~s(attachment; filename="#{ascii}"; filename*=UTF-8''#{utf8})
  end
end
