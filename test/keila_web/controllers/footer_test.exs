defmodule KeilaWeb.FooterTest do
  use KeilaWeb.ConnCase

  test "the footer is one row of four links", %{conn: conn} do
    {conn, _project} = with_login_and_project(conn)
    html = conn |> get(Routes.project_path(conn, :index)) |> html_response(200)

    [footer] = Regex.run(~r{<footer.*</footer>}s, html)
    assert length(Regex.scan(~r/class="footer__link"/, footer)) == 4
    # The AGPL source link and the note about Keila stay
    assert footer =~ "AGPL-3.0"
    assert footer =~ "https://github.com/pentacent/keila"
    refute footer =~ "<h2"
    refute footer =~ "<h3"
  end
end
