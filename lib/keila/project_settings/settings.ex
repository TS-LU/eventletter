defmodule Keila.ProjectSettings.Settings do
  @moduledoc """
  Settings of one project (ADR 0019). An empty field means "use the default",
  so the table needs no change when a project is created.
  """
  use Keila.Schema, prefix: "nps"

  @languages ~w(de en fr lb)
  @purposes ~w(political religious ideological trade_union other_special)

  @doc "Purposes of an organisation that make the participation a special category (Art. 9 GDPR)."
  @spec purposes() :: [String.t()]
  def purposes, do: @purposes

  @doc "Languages a project can write its texts in."
  @spec languages() :: [String.t()]
  def languages, do: @languages

  schema "project_settings" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)

    field(:language, :string)
    field(:signature, :string)
    field(:footer_text, :string)

    belongs_to(:default_sender, Keila.Mailings.Sender, type: Keila.Mailings.Sender.Id)
    belongs_to(:default_template, Keila.Templates.Template, type: Keila.Templates.Template.Id)
    field(:time_zone, :string)
    field(:appointment_language, :string)
    field(:export_level, :string)
    field(:trash_days, :integer)
    # Months after the end of a poll until its answers are deleted (empty: never).
    field(:poll_retention_months, :integer)
    # What is measured in newsletters: "off" (empty) or "counted".
    field(:tracking_level, :string)
    # Days until opens and clicks of single persons become sums (empty: 90).
    field(:tracking_retention_days, :integer)
    # Named on the public registration form (ADR 0031).
    field(:data_controller, :string)
    field(:privacy_url, :string)

    # Privacy by default (ADR 0032).
    field(:organisation_purposes, {:array, :string}, default: [])
    field(:purpose_set_at, :utc_datetime)
    field(:data_controller_address, :string)
    field(:data_controller_email, :string)
    field(:supervisory_authority, :string)
    field(:dpo_appointed, :boolean, default: false)
    field(:dpo_contact, :string)
    field(:retention_months, :integer)
    field(:retention_reason, :string)
    field(:last_name_optional, :boolean, default: false)

    # Names and answers for AI assistants (ADR 0043), changed only by
    # Keila.Mcp.PersonalData. Off while the time is empty.
    field(:assistant_provider, :string)
    field(:assistant_personal_since, :utc_datetime)

    timestamps()
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t(t())
  def changeset(struct, params) do
    struct
    |> cast(params, [
      :language,
      :signature,
      :footer_text,
      :default_sender_id,
      :default_template_id,
      :time_zone,
      :appointment_language,
      :export_level,
      :trash_days,
      :poll_retention_months,
      :tracking_level,
      :tracking_retention_days,
      :data_controller,
      :privacy_url,
      :organisation_purposes,
      :data_controller_address,
      :data_controller_email,
      :supervisory_authority,
      :dpo_appointed,
      :dpo_contact,
      :retention_months,
      :retention_reason,
      :last_name_optional,
      :purpose_set_at
    ])
    |> validate_privacy()
    |> update_change(:data_controller, &blank_to_nil/1)
    |> update_change(:privacy_url, &blank_to_nil/1)
    |> validate_length(:data_controller, max: 255)
    |> validate_length(:privacy_url, max: 255)
    |> validate_format(:privacy_url, ~r{\Ahttps?://[^\s<>"]+\z},
      message: "must start with http:// or https://"
    )
    |> update_change(:language, &blank_to_nil/1)
    |> update_change(:signature, &blank_to_nil/1)
    |> update_change(:footer_text, &blank_to_nil/1)
    |> update_change(:time_zone, &blank_to_nil/1)
    |> update_change(:appointment_language, &blank_to_nil/1)
    |> validate_inclusion(:language, @languages)
    |> validate_inclusion(:appointment_language, @languages)
    |> validate_time_zone()
    |> update_change(:export_level, &blank_to_nil/1)
    |> validate_export_level()
    |> validate_inclusion(:tracking_level, ["off", "counted"])
    |> validate_number(:tracking_retention_days,
      greater_than_or_equal_to: Keila.Tracking.Retention.min_days(),
      less_than_or_equal_to: Keila.Tracking.Retention.max_days()
    )
    |> validate_number(:trash_days,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: Keila.Trash.instance_days()
    )
    |> validate_number(:poll_retention_months,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: Keila.Polls.Retention.max_months()
    )
    |> validate_length(:signature, max: 1000)
    |> validate_length(:footer_text, max: 200)
  end

  @doc "Switches names and answers for AI assistants on, or off without a time."
  @spec assistant_changeset(t(), String.t() | nil, DateTime.t() | nil) :: Ecto.Changeset.t(t())
  def assistant_changeset(struct, _provider, nil),
    do: change(struct, assistant_provider: nil, assistant_personal_since: nil)

  def assistant_changeset(struct, provider, since) do
    struct
    |> cast(%{assistant_provider: provider}, [:assistant_provider])
    |> update_change(:assistant_provider, &blank_to_nil/1)
    |> validate_required([:assistant_provider])
    |> validate_length(:assistant_provider, max: 100)
    |> put_change(:assistant_personal_since, since)
  end

  # Only the shape is checked here; whether the open registration may be
  # switched on is decided by Keila.Privacy.ready?/1.
  defp validate_privacy(changeset) do
    changeset
    |> update_change(:data_controller_address, &blank_to_nil/1)
    |> update_change(:data_controller_email, &blank_to_nil/1)
    |> update_change(:supervisory_authority, &blank_to_nil/1)
    |> update_change(:dpo_contact, &blank_to_nil/1)
    |> update_change(:retention_reason, &blank_to_nil/1)
    |> validate_length(:data_controller_address, max: 255)
    |> validate_length(:data_controller_email, max: 254)
    |> validate_length(:supervisory_authority, max: 255)
    |> validate_length(:dpo_contact, max: 255)
    |> validate_length(:retention_reason, max: 1000)
    |> validate_format(:data_controller_email, ~r{\A[^\s<>"@]+@[^\s<>"@]+\z},
      message: "is not a valid email address"
    )
    |> validate_subset(:organisation_purposes, @purposes)
    |> validate_number(:retention_months, greater_than_or_equal_to: 1, less_than_or_equal_to: 120)
    |> validate_longer_retention()
  end

  # Keeping the data longer than the default needs a reason that is written down.
  defp validate_longer_retention(changeset) do
    months = get_field(changeset, :retention_months)
    reason = get_field(changeset, :retention_reason)

    if is_integer(months) and months > Keila.Privacy.default_retention_months() and is_nil(reason) do
      add_error(changeset, :retention_reason, "can't be blank")
    else
      changeset
    end
  end

  defp validate_time_zone(changeset) do
    validate_change(changeset, :time_zone, fn :time_zone, zone ->
      case DateTime.now(zone) do
        {:ok, _} -> []
        {:error, _} -> [time_zone: "is not a known time zone"]
      end
    end)
  end

  # A project can be stricter than the instance, never looser (ADR 0025).
  defp validate_export_level(changeset) do
    instance = Keila.Exports.instance_level()

    validate_change(changeset, :export_level, fn :export_level, level ->
      allowed =
        for l <- Keila.Exports.levels(),
            not Keila.Exports.looser?(l, instance),
            do: to_string(l)

      if level in allowed, do: [], else: [export_level: "is not allowed on this instance"]
    end)
  end

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(value), do: value
end
