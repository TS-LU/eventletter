defmodule Keila.Events.PlacesTest do
  use Keila.DataCase, async: false

  alias Keila.Events
  alias Keila.Events.Notification

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, %{"name" => "Club"})
    sender = insert!(:mailings_sender, project_id: project.id)
    %{project: project, sender: sender}
  end

  defp event(%{project: project, sender: sender}, params, people \\ 4) do
    params =
      Map.merge(
        %{
          "title" => "Excursion",
          "starts_at" => "2030-06-01T10:00:00Z",
          "sender_id" => sender.id,
          "capacity" => "3",
          "waitlist_enabled" => "true",
          "max_guests" => "2"
        },
        params
      )

    {:ok, event} = Events.create_event(project.id, params)
    contacts = for _ <- 1..people, do: insert!(:contact, project_id: project.id)
    {:ok, _} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
    {:ok, _} = Events.send_invitations(event, :system)

    participants =
      Enum.map(contacts, fn contact ->
        Repo.get_by!(Keila.Events.Participant, event_id: event.id, contact_id: contact.id)
      end)

    {Events.get_event(event.id), participants}
  end

  defp accept(participant, guests \\ 0) do
    {:ok, updated} = Events.reply(participant.id, :accept, guests: guests)
    updated
  end

  defp state(participant), do: Events.get_participant(participant.id).state

  defp promotions(event),
    do: Repo.all(from(n in Notification, where: n.event_id == ^event.id and n.kind == :promoted))

  test "guests take places, and only as many as the event allows", context do
    {event, [a, b | _]} = event(context, %{})

    assert accept(a, 9).guest_count == 2
    assert Events.places_taken(event) == 3
    assert accept(b).state == :waitlisted
    assert %{expected: 3, guests: 2, waitlisted: 1} = Events.counts(event)
  end

  test "who declines frees places for the people waiting, with an email", context do
    {event, [a, b, c, d]} = event(context, %{})
    accept(a)
    accept(b)
    accept(c)
    assert accept(d).state == :waitlisted

    {:ok, _} = Events.reply(a.id, :decline)

    assert state(d) == :accepted
    assert [notification] = promotions(event)
    assert notification.participant_id == d.id
  end

  test "a larger group waits on while a smaller one moves up", context do
    {_event, [a, b, c, d]} = event(context, %{})
    accept(a, 2)
    assert accept(b, 1).state == :waitlisted
    assert accept(c).state == :waitlisted
    assert accept(d).state == :waitlisted

    {:ok, _} = Events.reply(a.id, :accept, guests: 1)

    assert state(b) == :waitlisted
    assert state(c) == :accepted
    assert state(d) == :waitlisted
  end

  test "more places move people up", context do
    {event, [a, b, c, d]} = event(context, %{"capacity" => "1"})
    accept(a)
    Enum.each([b, c, d], &accept/1)

    {:ok, _} = Events.update_event(event, %{"capacity" => "3"}, :system)

    assert Enum.map([b, c, d], &state/1) == [:accepted, :accepted, :waitlisted]
    assert length(promotions(event)) == 2
  end

  test "removing someone frees the place", context do
    {_event, [a, b | _]} = event(context, %{"capacity" => "1"})
    accept(a)
    accept(b)

    {:ok, _} = Events.remove_participant(Events.get_participant(a.id), :system)

    assert state(b) == :accepted
  end

  test "who has a place keeps it when more guests do not fit", context do
    {_event, [a, b | _]} = event(context, %{})
    accept(a, 1)
    accept(b)

    assert {:error, :full} = Events.reply(a.id, :accept, guests: 2)
    assert %{state: :accepted, guest_count: 1} = Events.get_participant(a.id)
  end

  test "without a waiting list a full event refuses", context do
    {_event, [a, b | _]} = event(context, %{"capacity" => "1", "waitlist_enabled" => "false"})
    accept(a)

    assert {:error, :full} = Events.reply(b.id, :accept)
    assert state(b) == :pending
  end
end
