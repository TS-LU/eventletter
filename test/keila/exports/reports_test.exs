defmodule Keila.Exports.ReportsTest do
  use Keila.DataCase, async: true

  alias Keila.Events
  alias Keila.Exports.Reports
  alias Keila.Polls

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))

    contacts =
      for {email, first, last} <- [
            {"anna.muster@example.org", "Annabelle", "Musterfrau"},
            {"ben.beispiel@example.org", "Benedikt", "Beispielmann"}
          ] do
        insert!(:contact,
          project_id: project.id,
          email: email,
          first_name: first,
          last_name: last
        )
      end

    %{project: project, contacts: contacts}
  end

  defp assert_no_person(sheets, contacts) do
    text = sheets |> Keila.Tables.csv() |> String.downcase()

    for contact <- contacts,
        value <- [contact.email, contact.first_name, contact.last_name] do
      refute text =~ String.downcase(value)
    end
  end

  test "the report of an event counts replies and names nobody", %{
    project: project,
    contacts: contacts
  } do
    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Board meeting",
        "starts_at" => ~U[2099-03-02 18:00:00Z],
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in"
      })

    {:ok, 2} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
    [first | _] = Events.get_event_participants(event)
    Repo.update!(Ecto.Changeset.change(first, state: :accepted, attendance: :present))

    assert [{_, [_ | replies]}, {_, [_ | attendance]}] = sheets = Reports.event(event)
    assert Enum.sum(Enum.map(replies, &List.last/1)) == 2
    assert attendance == [["Present", 1]]
    assert_no_person(sheets, contacts)
  end

  test "the report of a date poll counts answers and names nobody", %{
    project: project,
    contacts: contacts
  } do
    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Next meeting",
        "time_zone" => "Europe/Luxembourg",
        "options" => [
          %{starts_at: ~U[2099-03-02 18:00:00Z], all_day: false, position: 0},
          %{starts_at: ~U[2099-03-03 18:00:00Z], all_day: false, position: 1}
        ]
      })

    {:ok, 2} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    [participant | _] = Polls.get_poll_participants(poll)
    [first, second] = poll.options

    {:ok, _} =
      Polls.answer(participant, %{to_string(first.id) => "yes", to_string(second.id) => "no"})

    assert [{_, [["On the list", 2], ["Invited", 0], ["Answered", 1]]}, {_, [_header | dates]}] =
             sheets = Reports.poll(poll)

    assert dates == [["2099-03-02 19:00", 1, 0, 0], ["2099-03-03 19:00", 0, 0, 1]]
    assert_no_person(sheets, contacts)
  end
end
