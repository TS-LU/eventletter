defmodule Keila.Notices do
  @moduledoc """
  Two notices that a person has to read to the end and acknowledge (ADR 0033).

  ## Important notes before the start

  Texts for the first administrator of an instance: what running an instance
  means, which duties an operator typically has, where the source code is.
  They are information. They add no terms of use and take nothing away from
  the rights under the AGPL, so the notice asks for an acknowledgement
  ("taken note of"), not for an agreement. The Markdown files are in
  `priv/notices/install.<language>.md`. English is required; other languages
  fall back to English, Luxembourgish first to German. The version of the
  notice is a digest of the English text, so a changed text is shown again.
  One acknowledgement by an administrator is enough for the instance.

  With `MANAGED_SERVICE`, somebody else runs the instance for the person who
  manages it. The files are then `priv/notices/install_managed.<language>.md`,
  with the same fallbacks, and their own version.

  ## Terms of use of the operator

  An operator who wants one puts a Markdown file at `TERMS_FILE`. It is shown
  at the registration of an account, which then needs the acknowledgement.
  Without a file there is no step. The text is the operator's own; EventLetter
  only provides the technique.
  """

  import Ecto.Query
  alias Keila.Notices.Acknowledgement
  alias Keila.Repo

  @fallbacks %{"lb" => ["lb", "de", "en"], "de" => ["de", "en"], "fr" => ["fr", "en"]}

  @type notice :: %{
          kind: String.t(),
          version: String.t(),
          hash: String.t(),
          locale: String.t(),
          html: String.t()
        }

  @doc "Whether the notice before the start is shown at all. Off in tests only."
  @spec install_notice_enabled?() :: boolean()
  def install_notice_enabled?() do
    Keyword.get(config(), :install_notice, true) and not Keila.Demo.enabled?()
  end

  @doc "The notice before the start in `locale`, or `nil` without a text."
  @spec install_notice(String.t()) :: notice() | nil
  def install_notice(locale) do
    with {:ok, canonical} <- File.read(install_path("en")),
         {language, text} when is_binary(text) <- install_text(locale) do
      build("install", digest(canonical), text, language)
    else
      _ -> nil
    end
  end

  @doc "The version of the notice before the start (digest of the English text)."
  @spec install_version() :: String.t() | nil
  def install_version() do
    case File.read(install_path("en")) do
      {:ok, canonical} -> digest(canonical)
      _ -> nil
    end
  end

  @doc "Whether an administrator still has to acknowledge the notice before the start."
  @spec install_pending?() :: boolean()
  def install_pending?() do
    case install_version() do
      nil -> false
      version -> not acknowledged?("install", version)
    end
  end

  @doc "The first acknowledgement of the notice before the start, or `nil`."
  @spec install_acknowledgement() :: Acknowledgement.t() | nil
  def install_acknowledgement() do
    with version when is_binary(version) <- install_version() do
      from(a in Acknowledgement,
        where: a.kind == "install" and a.version == ^version,
        order_by: [asc: a.id],
        limit: 1
      )
      |> Repo.one()
    end
  end

  @doc "The terms of the operator, or `nil` when there is no file."
  @spec terms() :: notice() | nil
  def terms() do
    with path when is_binary(path) and path != "" <- Keyword.get(config(), :terms_file),
         {:ok, text} <- File.read(path),
         true <- String.trim(text) != "" do
      build("terms", digest(text), text, "")
    else
      _ -> nil
    end
  end

  @doc """
  Records that `user` has acknowledged `notice`. Returns `:ok`.
  """
  @spec acknowledge(notice(), Keila.Auth.User.t()) :: :ok
  def acknowledge(notice, user) do
    Repo.insert!(%Acknowledgement{
      kind: notice.kind,
      version: notice.version,
      text_hash: notice.hash,
      locale: notice.locale,
      user_id: user.id,
      user_email: user.email
    })

    :ok
  end

  @doc "Whether the posted hash and checkbox match the text that was shown."
  @spec valid_acknowledgement?(notice(), term(), term()) :: boolean()
  def valid_acknowledgement?(notice, acknowledged, hash) do
    acknowledged == "true" and hash == notice.hash
  end

  defp acknowledged?(kind, version) do
    Repo.exists?(from(a in Acknowledgement, where: a.kind == ^kind and a.version == ^version))
  end

  defp build(kind, version, text, language) do
    %{
      kind: kind,
      version: version,
      hash: digest(text),
      locale: language,
      html: Keila.Markdown.to_html!(text)
    }
  end

  defp install_text(locale) do
    @fallbacks
    |> Map.get(locale, ["en"])
    |> Enum.find_value(fn language ->
      case File.read(install_path(language)) do
        {:ok, text} -> {language, text}
        _ -> nil
      end
    end)
  end

  defp install_path(language) do
    if language =~ ~r/^[a-z]{2}$/ do
      Path.join(dir(), "#{install_name()}.#{language}.md")
    else
      Path.join(dir(), "#{install_name()}.en.md")
    end
  end

  defp install_name() do
    if Keyword.get(config(), :managed, false), do: "install_managed", else: "install"
  end

  defp digest(text), do: :crypto.hash(:sha256, text) |> Base.encode16(case: :lower)

  defp dir(), do: Keyword.get(config(), :dir) || Path.join(:code.priv_dir(:keila), "notices")

  defp config(), do: Application.get_env(:keila, __MODULE__, [])
end
