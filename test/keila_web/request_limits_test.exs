defmodule KeilaWeb.RequestLimitsTest do
  use KeilaWeb.ConnCase, async: true

  defp send_body(conn, content_type, body) do
    conn
    |> put_req_header("content-type", content_type)
    |> post("/no-such-page", body)
  end

  defp multipart(filename, content) do
    disposition =
      case filename do
        nil -> ~s(form-data; name="text")
        name -> ~s(form-data; name="file"; filename="#{name}")
      end

    "--x\r\ncontent-disposition: #{disposition}\r\n\r\n#{content}\r\n--x--\r\n"
  end

  defp too_large?(conn, content_type, body) do
    send_body(conn, content_type, body)
    false
  rescue
    Plug.Parsers.RequestTooLargeError -> true
    Phoenix.Router.NoRouteError -> false
  end

  test "an uploaded file of 10 MB is accepted", %{conn: conn} do
    body = multipart("agenda.pdf", String.duplicate("a", 10_000_000))
    refute too_large?(conn, "multipart/form-data; boundary=x", body)
  end

  test "uploads of more than 12 MB are refused", %{conn: conn} do
    body = multipart("agenda.pdf", String.duplicate("a", 12_500_000))
    assert too_large?(conn, "multipart/form-data; boundary=x", body)
  end

  test "form fields of a multipart request are limited to 1 MB", %{conn: conn} do
    body = multipart(nil, String.duplicate("a", 1_500_000))
    assert too_large?(conn, "multipart/form-data; boundary=x", body)
  end

  test "a JSON body of several megabytes is accepted", %{conn: conn} do
    body = Jason.encode!(%{"data" => String.duplicate("a", 5_000_000)})
    refute too_large?(conn, "application/json", body)
  end
end
