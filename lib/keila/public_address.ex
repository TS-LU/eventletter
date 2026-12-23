defmodule Keila.PublicAddress do
  @moduledoc """
  The last part of the address of a public page: of a form, of a sent campaign
  in the archive and of the registration page of an event.

  Every entry has a random `public_key`. `id_address` says whether the address
  with the id works as well:

  - `nil`: the entry never had such an address.
  - `true`: the entry exists since before the random keys. The address with the
    id is the one that was shared, so it stays the one that is shown.
  - `false`: somebody switched it off.
  """
  import Ecto.Query
  alias Keila.Repo

  @doc "The part that goes into the address of `record`."
  @spec segment(struct()) :: String.t()
  def segment(%{id_address: true, id: id}), do: to_string(id)
  def segment(%{public_key: key}) when is_binary(key), do: key
  def segment(%{id: id}), do: to_string(id)

  @doc "The id of the entry that the address part `segment` leads to, or `nil`."
  @spec resolve(module(), term()) :: String.t() | integer() | nil
  def resolve(schema, segment) when is_binary(segment) do
    query =
      cond do
        match?({:ok, _}, schema.__schema__(:type, :id).decode(segment)) ->
          from(e in schema, where: e.id == ^segment and e.id_address == true)

        segment =~ ~r/\A[0-9a-f]{32}\z/ ->
          from(e in schema, where: e.public_key == ^segment)

        true ->
          nil
      end

    query && Repo.one(from(e in query, select: e.id))
  end

  def resolve(_schema, _segment), do: nil

  @doc "Switches the address with the id off or on, for entries that had one."
  @spec set_id_address(struct(), boolean()) :: {:ok, struct()} | :error
  def set_id_address(%{id_address: current} = record, enabled?)
      when is_boolean(current) and is_boolean(enabled?) do
    record |> Ecto.Changeset.change(id_address: enabled?) |> Repo.update()
  end

  def set_id_address(_record, _enabled?), do: :error
end
