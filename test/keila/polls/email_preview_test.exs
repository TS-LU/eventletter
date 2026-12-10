defmodule Keila.Polls.EmailPreviewTest do
  use Keila.DataCase, async: true

  alias Keila.Polls
  alias Keila.Polls.{EmailPreview, Notification}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    sender = insert!(:mailings_sender, project_id: project.id)
    %{project: project, sender: sender}
  end

  defp at(days) do
    DateTime.utc_now() |> DateTime.add(days * 86_400, :second) |> DateTime.truncate(:second)
  end

  defp poll!(project, attrs \\ %{}) do
    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Next board meeting",
            "time_zone" => "Europe/Luxembourg",
            "closes_at" => at(5),
            "options" => [%{"starts_at" => at(10)}, %{"starts_at" => at(11)}]
          },
          attrs
        )
      )

    Polls.get_poll(poll.id)
  end

  test "the preview shows the invitation for the first invitee", %{
    project: project,
    sender: sender
  } do
    poll = poll!(project, %{"sender_id" => sender.id, "language" => "de"})
    contact = insert!(:contact, project_id: project.id, first_name: "Anna", last_name: "Muster")
    {:ok, 1} = Polls.add_participants(poll, [contact.id])

    assert {:ok, preview} = EmailPreview.render(poll, :invitation)
    assert preview.subject == "Terminumfrage: Next board meeting"
    assert preview.recipient == "Anna Muster"
    assert preview.html_body =~ "Hallo Anna"

    assert {:ok, reminder} = EmailPreview.render(poll, :reminder)
    refute reminder.subject == preview.subject
  end

  test "without invitees the preview uses an invented person", %{
    project: project,
    sender: sender
  } do
    poll = poll!(project, %{"sender_id" => sender.id})
    assert {:ok, %{recipient: "Alex Example"}} = EmailPreview.render(poll, :invitation)
  end

  test "preview and test email need a sender", %{project: project} do
    poll = poll!(project)
    assert {:error, :no_sender} = EmailPreview.render(poll, :invitation)
    assert {:error, :no_sender} = EmailPreview.send_test(poll, :invitation, "me@example.org")
  end

  test "the test email goes only to the given address", %{project: project, sender: sender} do
    poll = poll!(project, %{"sender_id" => sender.id})
    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])

    assert :ok = EmailPreview.send_test(poll, :invitation, "me@example.org")

    message = Repo.one!(Keila.Mailings.Message)
    assert message.recipient_email == "me@example.org"
    assert message.subject =~ "[Test] "
    assert Repo.aggregate(Notification, :count) == 0
    assert [%{invited_at: nil}] = Polls.get_poll_participants(poll)
  end

  test "the check lists problems and notes", %{project: project, sender: sender} do
    empty = poll!(project, %{"options" => [], "closes_at" => nil})
    check = EmailPreview.send_check(empty)
    assert :no_options in check.problems
    assert :no_sender in check.problems
    assert :no_recipients in check.problems
    assert :no_closing_time in check.notes

    poll = poll!(project, %{"sender_id" => sender.id})
    active = insert!(:contact, project_id: project.id)
    gone = insert!(:contact, project_id: project.id, status: :unsubscribed)
    {:ok, 2} = Polls.add_participants(poll, [active.id, gone.id])

    assert %{problems: [], recipients: 1, inactive: 1, notes: [:inactive_skipped]} =
             EmailPreview.send_check(poll)

    past = poll!(project, %{"sender_id" => sender.id, "closes_at" => at(-1)})
    assert :closes_in_past in EmailPreview.send_check(past).problems
  end
end
