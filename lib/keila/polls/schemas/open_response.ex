defmodule Keila.Polls.OpenResponse do
  @moduledoc """
  The answer of one person to an open date poll. It belongs to no
  contact, also when a contact has the same address.

  `link_key` is the random part of the personal link. The address is optional
  and kept only for the emails the person asked for (`wants_link`,
  `wants_date`).
  """
  use Keila.Schema, prefix: "por"

  @link_key_bytes 16

  schema "poll_open_responses" do
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)

    # Redacted in logs and error messages
    field(:name, :string, redact: true)
    field(:email, :string, redact: true)
    field(:wants_link, :boolean, default: false)
    field(:wants_date, :boolean, default: false)
    field(:email_confirmed_at, :utc_datetime)
    field(:link_key, :binary, redact: true)

    has_many(:votes, Keila.Polls.OpenVote, foreign_key: :response_id)

    timestamps()
  end

  @doc "A new random key for a personal link."
  @spec new_link_key() :: binary()
  def new_link_key, do: :crypto.strong_rand_bytes(@link_key_bytes)

  @doc "Whether `key` has the form of a link key."
  defguard is_link_key(key) when is_binary(key) and byte_size(key) == @link_key_bytes

  @doc "The fields of a new answer."
  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:email, :wants_link, :wants_date])
    |> update_change(:email, &(&1 && &1 |> String.trim() |> String.downcase()))
    |> validate_length(:email, max: 254, count: :codepoints)
    # Only the plain form: no brackets, quotes, comments or spaces, with which
    # one address could be written in many ways
    |> validate_format(:email, ~r/\A[^\p{C}\s<>()"\\@]+@[^\p{C}\s<>()"\\@]+\z/u)
    |> Keila.EmailAddress.validate_email(:email)
    |> validate_email_purpose()
    |> put_name(params)
  end

  @doc "The fields that a person can change later."
  @spec update_changeset(t(), map()) :: Ecto.Changeset.t(t())
  def update_changeset(%__MODULE__{} = response, params), do: put_name(response, params)

  defp put_name(response, params) do
    response
    |> cast(params, [:name])
    |> update_change(:name, &(&1 && String.trim(&1)))
    |> validate_required([:name])
    # The database counts code points, too
    |> validate_length(:name, max: 100, count: :codepoints)
    # A name or initials: no link, markup or address, no control character and
    # nothing invisible or that turns the direction of the text
    |> validate_format(:name, ~r"\A[^\p{C}<>/:@]*\z"u)
  end

  # An address is stored only for an email that the person asked for.
  defp validate_email_purpose(changeset) do
    wanted? = get_field(changeset, :wants_link) or get_field(changeset, :wants_date)

    cond do
      wanted? ->
        validate_required(changeset, [:email])

      get_field(changeset, :email) ->
        add_error(changeset, :email, "needs a purpose", validation: :purpose)

      true ->
        changeset
    end
  end
end
