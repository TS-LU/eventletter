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

  test "Luxembourgish is chosen on purpose, not by the browser" do
    # With ?lang=lb
    Gettext.put_locale("en")

    build_conn(:get, "/?lang=lb")
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.fetch_query_params()
    |> KeilaWeb.PutLocalePlug.call([])

    assert Gettext.get_locale() == "lb"

    # A browser that asks for Luxembourgish first gets the next language
    assert locale_for("lb-LU,de;q=0.8,fr;q=0.5") == "de"
    assert locale_for("lb,fr;q=0.5") == "fr"
    assert locale_for("lb") == "en"
  end

  test "the account setting can be Luxembourgish" do
    user = insert!(:user, locale: "lb")
    Gettext.put_locale("en")

    build_conn()
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.assign(:current_user, user)
    |> KeilaWeb.PutLocalePlug.call([])

    assert Gettext.get_locale() == "lb"
  end
end
