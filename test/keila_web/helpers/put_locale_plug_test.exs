defmodule KeilaWeb.PutLocalePlugTest do
  use KeilaWeb.ConnCase

  defp locale_for(header) do
    Gettext.put_locale("en")

    build_conn()
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.put_req_header("accept-language", header)
    |> Plug.Conn.fetch_query_params()
    |> KeilaWeb.PutLocalePlug.call([])

    Gettext.get_locale()
  end

  test "a regional code stands for its base language" do
    assert locale_for("de-DE") == "de"
    assert locale_for("fr-FR,fr;q=0.9") == "fr"
    assert locale_for("pt-BR") == "pt_BR"
    assert locale_for("it-CH") == "it"
  end

  test "the order of the header still decides" do
    assert locale_for("en-GB,de;q=0.5") == "en"
    assert locale_for("de-AT,en;q=0.5") == "de"
    assert locale_for("xx-XX,fr;q=0.4") == "fr"
  end

  test "a plain language code works as before" do
    assert locale_for("de") == "de"
    assert locale_for("de,en;q=0.5") == "de"
  end
end
