defmodule Keila.WhatsNew do
  @moduledoc """
  Short notes on what changed in a version, shown once in a window after a
  user signs in to an updated instance, and on the page "What's new" in the
  account menu.

  The notes are Markdown files in `priv/whats_new/<version>.<language>.md`,
  for example `0.3.8.de.md`, with three to six points in everyday language.
  English is required; other languages fall back to English (Luxembourgish
  first to German). A version without a file shows no window.

  A user who has seen no version yet, such as a new user or every user of a
  new installation, gets no window: the current version is only remembered.
  """

  import Ecto.Query
  alias Keila.Repo
  alias Keila.WhatsNew.SeenVersion

  @fallbacks %{"lb" => ["lb", "de", "en"]}

  @type entry :: %{version: String.t(), html: String.t()}

  @doc "The version whose notes are shown in the window."
  @spec current_version() :: String.t()
  def current_version() do
    Keyword.get(config(), :version) || Keila.Instance.current_version()
  end

  @doc """
  Returns the notes of `version` in `locale` as HTML, or `nil` if there is no
  file for the version.
  """
  @spec entry(String.t(), String.t()) :: entry() | nil
  def entry(version, locale) do
    locale
    |> languages()
    |> Enum.find_value(fn language ->
      path = Path.join(dir(), "#{version}.#{language}.md")

      if valid_version?(version) and File.regular?(path) do
        %{version: version, html: path |> File.read!() |> Keila.Markdown.to_html!()}
      end
    end)
  end

  @doc "All versions with notes, newest first, in `locale`."
  @spec list(String.t()) :: [entry()]
  def list(locale) do
    dir()
    |> File.ls()
    |> case do
      {:ok, files} -> files
      _ -> []
    end
    |> Enum.flat_map(fn file ->
      case Regex.run(~r/^(\d+\.\d+\.\d+)\.en\.md$/, file) do
        [_, version] -> [version]
        _ -> []
      end
    end)
    |> Enum.sort(&(Version.compare(&1, &2) == :gt))
    |> Enum.map(&entry(&1, locale))
    |> Enum.reject(&is_nil/1)
  end

  @doc """
  Returns the notes to show to the user now, or `nil`. A user who has seen
  no version yet gets `nil`, and the current version is remembered.
  """
  @spec pending(Keila.Auth.User.id(), String.t()) :: entry() | nil
  def pending(user_id, locale) do
    version = current_version()

    cond do
      not valid_version?(version) ->
        nil

      not Repo.exists?(from(s in SeenVersion, where: s.user_id == ^user_id)) ->
        mark_seen(user_id, version)
        nil

      Repo.exists?(from(s in SeenVersion, where: s.user_id == ^user_id and s.version == ^version)) ->
        nil

      true ->
        entry(version, locale)
    end
  end

  @doc "Remembers that the user has seen the window of `version`."
  @spec mark_seen(Keila.Auth.User.id(), String.t()) :: :ok
  def mark_seen(user_id, version) do
    %SeenVersion{
      user_id: user_id,
      version: version,
      seen_at: DateTime.utc_now() |> DateTime.truncate(:second)
    }
    |> Repo.insert(on_conflict: :nothing, conflict_target: [:user_id, :version])

    :ok
  end

  @doc "Link to all changes of `version` in the public repository."
  @spec release_url(String.t()) :: String.t()
  def release_url(version), do: "https://github.com/TS-LU/eventletter/releases/tag/v#{version}"

  defp languages(locale) when is_binary(locale) do
    if locale =~ ~r/^[a-z]{2}$/,
      do: Map.get(@fallbacks, locale, Enum.uniq([locale, "en"])),
      else: ["en"]
  end

  defp languages(_locale), do: ["en"]

  defp valid_version?(version), do: is_binary(version) and version =~ ~r/^\d+\.\d+\.\d+$/

  defp dir(), do: Keyword.get(config(), :dir) || Path.join(:code.priv_dir(:keila), "whats_new")

  defp config(), do: Application.get_env(:keila, __MODULE__, [])
end
