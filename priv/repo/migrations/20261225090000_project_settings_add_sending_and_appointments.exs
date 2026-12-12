defmodule Keila.Repo.Migrations.ProjectSettingsAddSendingAndAppointments do
  use Ecto.Migration

  # Tabs "Sending" and "Appointments and polls" of the project settings
  # (ADR 0019). Empty means "use the default", so old rows stay valid.

  def change do
    alter table("project_settings") do
      add :default_sender_id, references("mailings_senders", on_delete: :nilify_all)
      add :default_template_id, references("templates", on_delete: :nilify_all)
      add :time_zone, :string
      add :appointment_language, :string
    end
  end
end
