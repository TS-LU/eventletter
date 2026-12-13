defmodule Keila.Repo.Migrations.PrivacyDefaults do
  use Ecto.Migration

  # Privacy by default for the open registration (ADR 0032): the purpose of
  # the organisation, the controller and supervisory authority named on the
  # public pages, the retention period, and the record of an explicit consent
  # for special categories of data (Art. 9 GDPR).

  def change do
    alter table("project_settings") do
      add :organisation_purposes, {:array, :string}, null: false, default: fragment("'{}'")
      add :purpose_set_at, :utc_datetime
      add :data_controller_address, :string
      add :data_controller_email, :string
      add :supervisory_authority, :string
      add :dpo_appointed, :boolean, null: false, default: false
      add :dpo_contact, :string
      add :retention_months, :integer
      add :retention_reason, :text
      add :last_name_optional, :boolean, null: false, default: false
    end

    alter table("events_registrations") do
      add :art9_consent_at, :utc_datetime
      add :consent_version, :string
      add :consent_locale, :string
    end

    alter table("events_participants") do
      add :art9_consent_at, :utc_datetime
      add :consent_version, :string
      add :consent_withdrawn_at, :utc_datetime
    end

    # Changes of the purpose of the organisation and of the retention period:
    # who changed what, and when. It holds no personal data of participants.
    create table("privacy_log") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :user_id, references("users", on_delete: :nilify_all)
      add :user_email, :string
      add :action, :string, null: false
      add :old_value, :text
      add :new_value, :text

      timestamps(updated_at: false)
    end

    create index("privacy_log", [:project_id, :inserted_at])
  end
end
