defmodule Keila.ProjectHome do
  @moduledoc """
  What the start page of a project shows besides its numbers: the next event
  with the state of its replies, and what happened last.
  """
  use Keila.Repo

  alias Keila.Contacts.Contact
  alias Keila.Events
  alias Keila.Events.{Event, Participant, Reminders}
  alias Keila.Mailings.Campaign
  alias Keila.Polls.Poll

  @activity_limit 5

  @type next_event :: %{
          event: Events.Event.t(),
          total: non_neg_integer(),
          answered: non_neg_integer(),
          can_remind?: boolean()
        }

  @type activity ::
          %{kind: :campaign_sent, at: DateTime.t(), id: any(), subject: String.t() | nil}
          | %{
              kind: :event_reply,
              at: DateTime.t(),
              id: any(),
              title: String.t(),
              name: String.t(),
              state: atom()
            }
          | %{
              kind: :poll_answers,
              at: DateTime.t(),
              id: any(),
              title: String.t(),
              count: pos_integer()
            }

  @type t :: %{next: next_event() | nil, activity: [activity()]}

  @spec load(Keila.Projects.Project.id(), DateTime.t()) :: t()
  def load(project_id, now \\ DateTime.utc_now()) do
    %{next: next_event(project_id, now), activity: activity(project_id)}
  end

  defp next_event(project_id, now) do
    case Events.get_next_event(project_id, now) do
      nil ->
        nil

      event ->
        {total, answered} = replies(event)

        %{
          event: event,
          total: total,
          answered: answered,
          can_remind?:
            not is_nil(event.invitations_sent_at) and
              DateTime.compare(event.starts_at, now) == :gt and
              Reminders.manual_recipients(event, now) != []
        }
    end
  end

  # Invited contacts and those who replied themselves or through an organiser.
  defp replies(%{id: event_id}) do
    from(p in Participant,
      where: p.event_id == ^event_id and not is_nil(p.contact_id),
      where: p.state != :cancelled_by_organiser,
      select: {count(p.id), count(p.replied_at)}
    )
    |> Repo.one()
  end

  @doc """
  The last sent campaigns, replies to events and answers to date polls of a
  project, newest first. Answers to a date poll are only counted per poll, so
  an anonymous poll tells nothing about who answered when.
  """
  @spec activity(Keila.Projects.Project.id()) :: [activity()]
  def activity(project_id) do
    (sent_campaigns(project_id) ++ event_replies(project_id) ++ poll_answers(project_id))
    |> Enum.sort_by(& &1.at, {:desc, DateTime})
    |> Enum.take(@activity_limit)
  end

  defp sent_campaigns(project_id) do
    from(c in Campaign,
      where: c.project_id == ^project_id and not is_nil(c.sent_at),
      order_by: [desc: c.sent_at],
      limit: @activity_limit,
      select: %{id: c.id, at: c.sent_at, subject: c.subject}
    )
    |> Repo.all()
    |> Enum.map(&Map.put(&1, :kind, :campaign_sent))
  end

  defp event_replies(project_id) do
    from(p in Participant,
      join: c in Contact,
      on: c.id == p.contact_id,
      join: e in Event,
      on: e.id == p.event_id,
      where: p.project_id == ^project_id and e.state != :archived,
      where: p.replied_by == :self and not is_nil(p.replied_at),
      order_by: [desc: p.replied_at],
      limit: @activity_limit,
      select: %{
        id: e.id,
        at: p.replied_at,
        title: e.title,
        state: p.state,
        first_name: c.first_name,
        last_name: c.last_name,
        email: c.email
      }
    )
    |> Repo.all()
    |> Enum.map(fn reply ->
      %{
        kind: :event_reply,
        id: reply.id,
        at: reply.at,
        title: reply.title,
        state: reply.state,
        name: contact_name(reply)
      }
    end)
  end

  defp contact_name(%{first_name: first, last_name: last, email: email}) do
    case [first, last] |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join(" ") do
      "" -> email
      name -> name
    end
  end

  defp poll_answers(project_id) do
    from(p in Keila.Polls.Participant,
      join: poll in Poll,
      on: poll.id == p.poll_id,
      where: p.project_id == ^project_id and poll.state != :archived,
      where: not is_nil(p.answered_at),
      group_by: [poll.id, poll.title],
      order_by: [desc: max(p.answered_at)],
      limit: @activity_limit,
      select: %{id: poll.id, at: max(p.answered_at), title: poll.title, count: count(p.id)}
    )
    |> Repo.all()
    |> Enum.map(&Map.put(&1, :kind, :poll_answers))
  end
end
