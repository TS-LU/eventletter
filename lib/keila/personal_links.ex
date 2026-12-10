defmodule Keila.PersonalLinks do
  @moduledoc """
  Signed personal links for events and polls (ADR 0002, ADR 0007).

  A link carries a record id, a link version and an HMAC over both. The key
  is derived from `SECRET_KEY_BASE`, so nothing secret is stored in the
  database. Raising the stored link version revokes all links issued before.

  Each kind of link uses its own `purpose`, so a link for one kind of record
  can never be used for another.
  """

  @doc "Returns the HMAC of a link for `purpose`, `id` and `version`."
  @spec hmac(String.t(), term(), term()) :: String.t()
  def hmac(purpose, id, version) when is_binary(purpose) do
    key = Application.get_env(:keila, KeilaWeb.Endpoint) |> Keyword.fetch!(:secret_key_base)
    message = purpose <> ":" <> to_string(id) <> ":" <> to_string(version)

    :crypto.mac(:hmac, :sha256, key, message)
    |> Base.url_encode64(padding: false)
  end

  @doc """
  Checks a link. `fetch` loads the record for `id` (or returns `nil`); the
  record must have a `link_version` field. Returns the record if the HMAC is
  valid for its current link version. The comparison runs in constant time,
  and invalid ids never raise.
  """
  @spec verify(String.t(), term(), term(), term(), (String.t() -> struct() | nil)) ::
          {:ok, struct()} | :error
  def verify(purpose, id, version, hmac, fetch)
      when is_binary(id) and is_binary(version) and is_binary(hmac) do
    expected = hmac(purpose, id, version)

    with true <- Plug.Crypto.secure_compare(expected, hmac),
         {version, ""} <- Integer.parse(version),
         %{link_version: ^version} = record <- safe_fetch(fetch, id) do
      {:ok, record}
    else
      _ -> :error
    end
  end

  def verify(_purpose, _id, _version, _hmac, _fetch), do: :error

  defp safe_fetch(fetch, id) do
    fetch.(id)
  rescue
    _ -> nil
  end
end
