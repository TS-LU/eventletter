defmodule Keila.Instance do
  alias __MODULE__.Instance
  alias __MODULE__.Release

  use Keila.Repo
  require Logger

  @moduledoc """
  This module provides easier access to the properties of the current Keila instance.
  """

  @doc """
  Returns the `Instance` struct that is persisted in the database.
  If it doesn't exist, creates a new `Instance` and returns it.
  """
  @spec get_instance() :: Instance.t()
  def get_instance() do
    case Repo.one(Instance) do
      nil -> Repo.insert!(%Instance{})
      instance -> instance
    end
  end

  @doc """
  Returns the version of the current Keila instance as a string.
  """
  @spec current_version() :: String.t()
  def current_version() do
    Application.spec(:keila, :vsn) |> to_string()
  end

  @default_source_code_url "https://github.com/TS-LU/eventletter"

  @doc """
  Link to the source code of the running version (AGPL-3.0 section 13). The
  public repository has a tag for every release; an operator who runs a
  modified version sets `SOURCE_CODE_URL`, which is used as given.
  """
  @spec source_code_url() :: String.t()
  def source_code_url do
    case Application.get_env(:keila, :source_code_url) do
      @default_source_code_url -> @default_source_code_url <> "/tree/v" <> current_version()
      url -> url
    end
  end

  @doc """
  Returns `true` if the update check has been enabled for the current instance.
  """
  @spec update_checks_enabled? :: boolean()
  def update_checks_enabled? do
    Application.get_env(:keila, :update_checks_enabled, true)
  end

  @doc """
  Returns `true` if updates are available.
  """
  @spec updates_available? :: boolean()
  def updates_available? do
    get_available_updates() != []
  end

  # Eventletter: newer versions come from the releases of EventLetter. This is
  # the only address the check calls.
  @release_url "https://api.github.com/repos/TS-LU/eventletter/releases"

  @doc """
  Fetches the releases of EventLetter that are newer than this instance.
  """
  @spec fetch_updates() :: [__MODULE__.Release.t()] | :error
  def fetch_updates() do
    options =
      Keyword.merge(
        [receive_timeout: 5_000, retry: false],
        Application.get_env(:keila, :update_check_request_options, [])
      )

    case Req.get(@release_url, options) do
      {:ok, %{status: 200, body: releases}} when is_list(releases) ->
        newer_releases(releases)

      _other ->
        Logger.info("Unable to fetch updates. Keeping the last successful result.")
        :error
    end
  end

  # Releases are tagged "vX.Y.Z"; drafts and pre-releases are left out.
  defp newer_releases(releases) do
    for %{"tag_name" => "v" <> version, "published_at" => published_at} = release <- releases,
        release["draft"] != true,
        release["prerelease"] != true,
        newer?(version) do
      Release.new!(%{version: version, published_at: published_at})
    end
  rescue
    Ecto.InvalidChangesetError -> :error
  end

  defp newer?(version) do
    case Version.parse(version) do
      {:ok, parsed} -> Version.compare(parsed, Version.parse!(current_version())) == :gt
      :error -> false
    end
  end

  @doc """
  The stored releases that are newer than this instance. Empty if the update
  check is turned off.
  """
  @spec get_available_updates() :: [__MODULE__.Release.t()]
  def get_available_updates() do
    if update_checks_enabled?() do
      # An upgrade may have passed some of the stored releases already.
      (Repo.one(from i in Instance, select: i.available_updates) || [])
      |> Enum.filter(&newer?(&1.version))
    else
      []
    end
  end
end
