defmodule KeilaWeb.ThemeAssetController do
  @moduledoc """
  Serves theme logos and instance font files (ADR 0004).

  Files come from the database or from files configured by the operator,
  never from user-supplied paths. Every response sets the content type from
  a check of the content, `X-Content-Type-Options: nosniff` and a
  restrictive content security policy, so an SVG opened directly cannot run
  scripts.
  """
  use KeilaWeb, :controller

  alias Keila.Themes

  @cache "public, max-age=86400"
  @csp "default-src 'none'; style-src 'unsafe-inline'; sandbox"

  def instance_logo(conn, _params) do
    serve(conn, Themes.get_instance_logo())
  end

  def instance_logo_dark(conn, _params) do
    serve(conn, Themes.get_instance_logo_dark())
  end

  def project_logo(conn, %{"project_id" => project_id}) do
    serve(conn, Themes.get_project_logo(project_id))
  end

  def font(conn, %{"kind" => kind}) when kind in ["heading.woff2", "body.woff2"] do
    kind = if kind == "heading.woff2", do: :heading, else: :body

    case Themes.get_instance_font(kind) do
      nil -> not_found(conn)
      data -> serve(conn, {data, "font/woff2"})
    end
  end

  def font(conn, _params), do: not_found(conn)

  defp serve(conn, {data, content_type}) do
    conn
    |> put_resp_content_type(content_type, nil)
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("content-security-policy", @csp)
    |> put_resp_header("cache-control", @cache)
    |> send_resp(200, data)
  end

  defp serve(conn, nil), do: not_found(conn)

  defp not_found(conn) do
    conn
    |> put_resp_content_type("text/plain")
    |> send_resp(404, "Not found")
  end
end
