defmodule KeilaWeb.PutLocalePlug do
  @moduledoc """
  Plug for setting the Gettext locale.

  When the `:current_user` assign is available and has a locale set, the locale
  is taken from the user’s settings. Otherwise the locales from the
  `accept-language` header are used.

  Eventletter: Luxembourgish is only chosen on purpose (account setting,
  `?lang=lb`, session). A browser that asks for Luxembourgish first and German
  or French next gets German or French, because most screens have no
  Luxembourgish texts yet.

  Eventletter: pages without a session use the plug with `session: false`.
  """

  @explicit_only ["lb"]

  alias Keila.Auth.User

  @spec init(list()) :: list()
  def init(opts), do: opts

  @spec call(Plug.Conn.t(), list()) :: Plug.Conn.t()
  def call(conn, opts) do
    case conn.assigns[:current_user] do
      %User{locale: locale} when is_binary(locale) ->
        put_locale(locale)
        conn

      _other ->
        put_locale_from_session(conn, Keyword.get(opts, :session, true))
    end
  end

  @doc "Uses `locale` for this request if the interface has it."
  @spec put_locale(String.t() | nil) :: :ok | :error
  def put_locale(locale) do
    locales = Application.get_env(:keila, KeilaWeb.Gettext) |> Keyword.fetch!(:locales)

    if locale in locales do
      Gettext.put_locale(locale)
      :ok
    else
      :error
    end
  end

  defp put_locale_from_session(conn, session?) do
    param_locale = conn.query_params["lang"]
    session_locale = if session?, do: Plug.Conn.get_session(conn, :locale)
    header_locales = get_header_locales(conn)

    locale =
      [param_locale, session_locale | header_locales]
      |> Enum.find(fn locale -> put_locale(locale) == :ok end)

    if session? and not is_nil(param_locale) and param_locale == locale do
      Plug.Conn.put_session(conn, :locale, locale)
    else
      conn
    end
  end

  defp get_header_locales(conn) do
    conn
    |> Plug.Conn.get_req_header("accept-language")
    |> Enum.join(",")
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.map(fn language ->
      case String.split(language, ";q=") do
        [language] ->
          {language, 1.0}

        [language, quality] ->
          case Float.parse(quality) do
            {quality, _} -> {language, quality}
            :error -> {language, 1.0}
          end
      end
    end)
    |> Enum.sort_by(&elem(&1, 1), :desc)
    |> Enum.map(&elem(&1, 0))
    |> Enum.map(&String.replace(&1, "-", "_"))
    |> Enum.flat_map(&with_base_language/1)
    |> Enum.reject(&(&1 in @explicit_only))
  end

  # Eventletter: a regional code such as "de-DE" also stands for its base
  # language, so that a browser that only sends "de-DE" gets the German pages.
  defp with_base_language(locale) do
    case String.split(locale, "_", parts: 2) do
      [base, _region] when base != "" -> [locale, String.downcase(base)]
      _other -> [locale]
    end
  end
end
