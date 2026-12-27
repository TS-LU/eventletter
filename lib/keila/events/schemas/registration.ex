defmodule Keila.Events.Registration do
  @moduledoc """
  A registration through the public page of an event that waits for the
  confirmation by email (ADR 0031). It becomes a contact and a participant
  only when confirmed, and is deleted then or after it expired.
  """
  use Keila.Schema, prefix: "evr"

  schema "events_registrations" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:event, Keila.Events.Event, type: Keila.Events.Event.Id)

    belongs_to(:message, Keila.Mailings.Message, type: Keila.Mailings.Message.Id)

    field(:email, :string)
    field(:first_name, :string)
    field(:last_name, :string)
    field(:guest_count, :integer, default: 0)
    field(:answers, :map)
    field(:guest_names, {:array, :string})
    field(:token_hash, :binary)
    field(:expires_at, :utc_datetime)
    # Explicit consent to special categories of data (Art. 9 GDPR, ADR 0032).
    # It is kept only until the registration is confirmed or has expired.
    field(:art9_consent, :boolean, virtual: true)
    field(:art9_consent_at, :utc_datetime)
    field(:consent_version, :string)
    field(:consent_locale, :string)

    timestamps()
  end

  @doc """
  The fields a visitor fills in. Options: `:last_name_optional` and
  `:consent_required` (the purpose of the organisation asks for an explicit
  consent, which is never pre-ticked).
  """
  def form_changeset(params, opts \\ []) do
    required =
      if opts[:last_name_optional] == true,
        do: [:email, :first_name],
        else: [:email, :first_name, :last_name]

    %__MODULE__{}
    |> cast(params, [:email, :first_name, :last_name, :guest_count, :art9_consent])
    |> update_change(:email, &(&1 && &1 |> String.trim() |> String.downcase()))
    |> validate_required(required)
    |> validate_consent(opts[:consent_required] == true)
    |> validate_length(:email, max: 254)
    |> validate_length(:first_name, max: 50)
    |> validate_length(:last_name, max: 50)
    # Names go into emails, so they cannot carry links or markup.
    |> validate_format(:first_name, ~r{\A[^\r\n\0<>/:@]*\z})
    |> validate_format(:last_name, ~r{\A[^\r\n\0<>/:@]*\z})
    |> Keila.EmailAddress.validate_email(:email)
  end

  defp validate_consent(changeset, true) do
    if get_field(changeset, :art9_consent) == true,
      do: changeset,
      else: add_error(changeset, :art9_consent, "must be accepted", validation: :acceptance)
  end

  defp validate_consent(changeset, false), do: changeset
end
