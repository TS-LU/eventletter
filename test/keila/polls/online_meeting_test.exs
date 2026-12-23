defmodule Keila.Polls.OnlineMeetingTest do
  use Keila.DataCase, async: true

  alias Keila.Polls
  alias Keila.Polls.{Emails, Ics}

  @url "https://meet.example.org/board"

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))

    starts_at =
      DateTime.utc_now() |> DateTime.add(10 * 86_400, :second) |> DateTime.truncate(:second)

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Next board meeting",
        "time_zone" => "Europe/Luxembourg",
        "language" => "de",
        "online_meeting_url" => @url,
        "options" => [%{"starts_at" => starts_at}]
      })

    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    [participant] = Polls.get_poll_participants(poll)

    %{project: project, poll: poll, participant: participant}
  end

  defp fixed(poll), do: %{poll | chosen_option_id: hd(poll.options).id}

  test "invitation, reminder and date emails name the link", %{
    poll: poll,
    participant: participant
  } do
    for {kind, poll} <- [
          invitation: poll,
          reminder: poll,
          date_fixed: fixed(poll),
          date_changed: fixed(poll)
        ] do
      content = Emails.build(kind, poll, participant)
      assert content.text_body =~ "Online-Treffen: " <> @url
      assert content.html_body =~ ~s(<a href="#{@url}")
    end
  end

  test "the calendar file of the chosen date names the link", %{poll: poll} do
    file = poll |> fixed() |> Ics.build() |> String.replace("\r\n ", "")

    assert file =~ "LOCATION:#{@url}\r\n"
    assert file =~ "URL:#{@url}\r\n"
    assert file =~ "DESCRIPTION:Online-Treffen: #{@url}\r\n"
  end

  test "a copy of the poll and the event from the chosen date keep the link", %{poll: poll} do
    {:ok, copy} = Polls.copy_poll(poll)
    assert copy.online_meeting_url == @url

    {:ok, closed} = Polls.close_poll(poll, to_string(hd(poll.options).id))
    {:ok, event} = Polls.create_event(Polls.get_poll(closed.id), :system)
    assert event.online_meeting_url == @url
  end
end
