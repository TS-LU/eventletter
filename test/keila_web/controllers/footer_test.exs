defmodule KeilaWeb.FooterTest do
  use KeilaWeb.ConnCase

  test "the footer is one row of three links", %{conn: conn} do
    {conn, _project} = with_login_and_project(conn)
    html = conn |> get(Routes.project_path(conn, :index)) |> html_response(200)

    [footer] = Regex.run(~r{<footer.*</footer>}s, html)
    assert length(Regex.scan(~r/class="footer__link"/, footer)) == 3
    # The AGPL source link stays; Keila is named on the licence page only
    assert footer =~ "AGPL-3.0"
    assert footer =~ ~s(href="#{Keila.Instance.source_code_url()}")
    refute footer =~ "Keila"
    refute html =~ "github.com/pentacent"
    refute footer =~ "<h2"
    refute footer =~ "<h3"
  end
end
