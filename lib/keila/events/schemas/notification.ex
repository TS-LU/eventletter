defmodule Keila.Events.Notification do
  @moduledoc """
  Outbox row for an event email to one participant.

  The row is written before the email is built. A worker checks just before
  sending that the notification is still current and hands it to Keila's
  transactional message pipeline. `dedupe_key` prevents duplicates on retries.
  """
  use Keila.Schema, prefix: "evn"

  @kinds Enum.with_index([
           :invitation,
           :update,
           :cancellation,
           :reminder,
           :confirmation,
           :message,
           :promoted
         ])
  @states Enum.with_index([:pending, :sent, :skipped, :failed])

  schema "events_notifications" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:event, Keila.Events.Event, type: Keila.Events.Event.Id)
    belongs_to(:participant, Keila.Events.Participant, type: Keila.Events.Participant.Id)
    belongs_to(:message, Keila.Mailings.Message, type: Keila.Mailings.Message.Id)
    belongs_to(:reminder_rule, Keila.Events.ReminderRule, type: Keila.Events.ReminderRule.Id)
    belongs_to(:event_message, Keila.Events.EventMessage, type: Keila.Events.EventMessage.Id)

    field(:kind, Ecto.Enum, values: @kinds)
    field(:event_version, :integer)
    field(:dedupe_key, :string)
    field(:state, Ecto.Enum, values: @states, default: :pending)
    field(:attempts, :integer, default: 0)
    field(:sent_at, :utc_datetime)

    timestamps()
  end

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [
      :project_id,
      :event_id,
      :participant_id,
      :kind,
      :event_version,
      :reminder_rule_id,
      :event_message_id,
      :dedupe_key
    ])
    |> validate_required([:project_id, :event_id, :participant_id, :kind, :event_version])
    |> put_dedupe_key()
    |> unique_constraint(:dedupe_key)
  end

  # A reminder is sent once per rule and participant (ADR 0006), even when
  # the event changes in between. A key given by the caller, such as the one
  # of a manual reminder (ADR 0009), is kept.
  defp put_dedupe_key(changeset) do
    case {get_field(changeset, :dedupe_key), get_field(changeset, :reminder_rule_id)} do
      {key, _rule_id} when is_binary(key) ->
        changeset

      {nil, nil} ->
        put_change(changeset, :dedupe_key, version_key(changeset))

      {nil, rule_id} ->
        put_change(
          changeset,
          :dedupe_key,
          "reminder:#{rule_id}:#{get_field(changeset, :participant_id)}"
        )
    end
  end

  defp version_key(changeset) do
    [:kind, :participant_id, :event_version]
    |> Enum.map(&to_string(get_field(changeset, &1)))
    |> Enum.join(":")
  end
end
