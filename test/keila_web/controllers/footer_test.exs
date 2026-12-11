defmodule KeilaWeb.FooterTest do
  use KeilaWeb.ConnCase

  test "footer headings are plain section titles and the links are links", %{conn: conn} do
    {conn, _project} = with_login_and_project(conn)
    html = conn |> get(Routes.project_path(conn, :index)) |> html_response(200)

    [footer] = Regex.run(~r{<footer.*</footer>}s, html)
    assert footer =~ ~s|<h2 id="footer-docs" class="footer__heading">|
    assert footer =~ ~s|<h2 id="footer-source" class="footer__heading">|
    assert length(Regex.scan(~r/class="footer__link"/, footer)) == 4
    refute footer =~ "<h3"
  end
end
