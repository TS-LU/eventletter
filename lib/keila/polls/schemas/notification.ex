defmodule Keila.Polls.Notification do
  @moduledoc """
  Outbox row for a date poll email to one participant (ADR 0007, step 3):
  the invitation or a reminder, and since ADR 0011 a reminder sent by hand
  the email that announces the chosen date (`date_fixed`, or
  `date_changed` for people who were told an earlier date), and the reminder
  to helpers on the day before their shift (`shift_reminder`). Works like
  `Keila.Events.Notification`; the `dedupe_key` (by default
  `<kind>:<participant>`) keeps every email from going out twice.
  """
  use Keila.Schema, prefix: "pln"

  @kinds Enum.with_index([
           :invitation,
           :reminder,
           :manual_reminder,
           :date_fixed,
           :date_changed,
           :shift_reminder
         ])
  @states Enum.with_index([:pending, :sent, :skipped, :failed])

  schema "poll_notifications" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)
    belongs_to(:participant, Keila.Polls.Participant, type: Keila.Polls.Participant.Id)
    belongs_to(:message, Keila.Mailings.Message, type: Keila.Mailings.Message.Id)

    field(:kind, Ecto.Enum, values: @kinds)
    field(:dedupe_key, :string)
    field(:state, Ecto.Enum, values: @states, default: :pending)
    field(:attempts, :integer, default: 0)
    field(:sent_at, :utc_datetime)

    timestamps()
  end

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:project_id, :poll_id, :participant_id, :kind, :dedupe_key])
    |> validate_required([:project_id, :poll_id, :participant_id, :kind])
    |> then(fn changeset ->
      if get_field(changeset, :dedupe_key) do
        changeset
      else
        put_change(
          changeset,
          :dedupe_key,
          "#{get_field(changeset, :kind)}:#{get_field(changeset, :participant_id)}"
        )
      end
    end)
    |> unique_constraint(:dedupe_key)
  end
end
