defmodule Keila.Polls.OrganizerNoticeTest do
  use Keila.DataCase, async: false
  use Oban.Testing, repo: Keila.Repo
  import Swoosh.TestAssertions

  alias Keila.Operations.Sending
  alias Keila.Polls
  alias Keila.Polls.{OrganizerNotice, OrganizerNoticeWorker, Participant, Poll}
  alias Keila.Roles
  alias Keila.Trash

  setup do
    user = insert!(:activated_user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project, user: user}
  end

  defp open_poll!(project, n, attrs \\ %{}) do
    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Summer party",
            "time_zone" => "Europe/Luxembourg",
            "notify_organizers" => true,
            "options" => [
              %{"starts_at" => ~U[2030-06-01 16:00:00Z]},
              %{"starts_at" => ~U[2030-06-02 16:00:00Z]}
            ]
          },
          attrs
        )
      )

    contacts =
      insert_n!(:contact, n, fn i -> [project_id: project.id, first_name: "Person#{i}"] end)

    {:ok, ^n} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    {poll, Polls.get_poll_participants(poll)}
  end

  defp answer!(poll, participant, value \\ "yes") do
    answers = Map.new(poll.options, &{to_string(&1.id), value})
    {:ok, participant} = Polls.answer_all(participant, answers)
    participant
  end

  defp member!(project, role) do
    user = insert!(:activated_user)
    :ok = Roles.add_member(project, user.email, role)
    user
  end

  defp notice_jobs do
    all_enqueued(worker: OrganizerNoticeWorker)
    |> Enum.map(&Map.take(&1.args, ["user_id", "count"]))
  end

  defp later(seconds), do: DateTime.add(DateTime.utc_now(), seconds, :second)

  test "is off unless it is switched on for the poll", %{project: project} do
    {poll, [first | _]} = open_poll!(project, 2, %{"notify_organizers" => false})
    refute poll.notify_organizers
    refute %Poll{}.notify_organizers

    answer!(poll, first)

    refute Repo.reload!(first).notice_pending
    assert OrganizerNotice.run() == 0
    assert notice_jobs() == []
  end

  test "new answers are bundled into one email per hour", %{project: project, user: user} do
    {poll, [first, second, third]} = open_poll!(project, 3)

    first = answer!(poll, first)
    answer!(poll, second)
    # Changing an answer before the email goes out does not count twice.
    answer!(poll, first, "no")

    assert OrganizerNotice.run() == 1
    assert notice_jobs() == [%{"user_id" => user.id, "count" => 2}]

    # Within the hour nothing goes out, and the next answers are kept.
    answer!(poll, third)
    assert OrganizerNotice.run(later(30 * 60)) == 0
    assert Repo.reload!(third).notice_pending

    assert OrganizerNotice.run(later(3601)) == 1
    assert Enum.any?(notice_jobs(), &(&1 == %{"user_id" => user.id, "count" => 1}))

    # Without new answers no email follows.
    assert OrganizerNotice.run(later(3 * 3600)) == 0
    assert length(notice_jobs()) == 2
  end

  test "an hour without news does not delay the next answer", %{project: project} do
    {poll, [first]} = open_poll!(project, 1)

    assert OrganizerNotice.run() == 0
    assert is_nil(Repo.reload!(poll).organizers_notified_at)

    answer!(poll, first)
    assert OrganizerNotice.run() == 1
  end

  test "a change after an email counts again, also from an older record", %{project: project} do
    {poll, [first]} = open_poll!(project, 1)

    read_before_the_email = answer!(poll, first)
    assert read_before_the_email.notice_pending
    assert OrganizerNotice.run() == 1

    answer!(poll, read_before_the_email, "no")
    assert Repo.reload!(first).notice_pending
  end

  test "goes to the confirmed responsible members only", %{project: project, user: user} do
    second = member!(project, :responsible)

    for role <- [:editor, :helper, :reader], do: member!(project, role)

    unconfirmed = insert!(:user)
    :ok = Roles.add_member(project, unconfirmed.email, :responsible)

    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)

    assert OrganizerNotice.run() == 2

    assert Enum.sort(Enum.map(notice_jobs(), & &1["user_id"])) ==
             Enum.sort([user.id, second.id])
  end

  test "is not sent to somebody who is no longer responsible", %{project: project} do
    second = member!(project, :responsible)
    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)
    assert OrganizerNotice.run() == 2

    :ok = Roles.set_role(project, second.id, :editor)
    assert OrganizerNotice.deliver(poll.id, second.id, 1) == :skipped
    assert_no_email_sent()
  end

  test "is not sent once the switch is off", %{project: project, user: user} do
    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)
    assert OrganizerNotice.run() == 1

    {:ok, _} = Polls.update_poll(poll, %{"notify_organizers" => false})
    assert OrganizerNotice.deliver(poll.id, user.id, 1) == :skipped
    assert_no_email_sent()
  end

  test "names the poll and the numbers, but no participant", %{project: project, user: user} do
    {poll, [first, second, third]} = open_poll!(project, 3)
    answer!(poll, first)
    answer!(poll, second)
    assert OrganizerNotice.run() == 1

    [job] = all_enqueued(worker: OrganizerNoticeWorker)
    assert :ok = perform_job(OrganizerNoticeWorker, job.args)

    {:email, email} = assert_email_sent()
    assert email.to == [{"", user.email}]
    assert email.subject == "New answers: Summer party"

    for body <- [email.text_body, email.html_body] do
      assert body =~ "2 people have answered or changed an answer in “Summer party”."
      assert body =~ "2 of 3 people on the list have answered."
      assert body =~ "/projects/#{project.id}/polls/#{poll.id}"

      for participant <- [first, second, third] do
        contact = Repo.preload(participant, :contact).contact
        refute body =~ contact.email
        refute body =~ contact.first_name
      end
    end
  end

  test "says nothing about the share of an empty list", %{project: project, user: user} do
    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)
    # Sign-ups without a contact are not part of "the people on the list".
    Repo.update_all(Keila.Polls.Participant, set: [contact_id: nil])

    assert OrganizerNotice.deliver(poll.id, user.id, 1) == :ok
    {:email, email} = assert_email_sent()
    assert email.text_body =~ "One person has answered or changed an answer"
    refute email.text_body =~ "people on the list have answered"
  end

  test "uses the language of the organiser", %{project: project, user: user} do
    user |> Ecto.Changeset.change(locale: "de") |> Repo.update!()
    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)

    assert OrganizerNotice.deliver(poll.id, user.id, 1) == :ok
    assert_email_sent(subject: "Neue Antworten: Summer party")
  end

  test "answers that organisers enter are no news", %{project: project} do
    {poll, [first]} = open_poll!(project, 1)
    {:ok, _} = Polls.enter_answers(poll, first, %{})

    refute Repo.reload!(first).notice_pending
    assert OrganizerNotice.run() == 0
  end

  test "an anonymous poll reports no numbers at all", %{project: project, user: user} do
    {poll, [first, second, _third]} = open_poll!(project, 3, %{"anonymous" => true})
    answer!(poll, first)

    refute Repo.reload!(first).notice_pending
    assert OrganizerNotice.run() == 1
    assert notice_jobs() == [%{"user_id" => user.id, "count" => 0}]

    after_one = OrganizerNotice.build(user, project, poll, 0)
    answer!(poll, second, "no")

    # The same email, however many have answered.
    assert OrganizerNotice.build(user, project, poll, 2) == after_one
    assert after_one.text_body =~ "There are new answers in “Summer party”."
    refute after_one.text_body =~ "people"
    refute after_one.text_body =~ "have answered"

    assert OrganizerNotice.run() == 0
    assert OrganizerNotice.run(later(3601)) == 1
    assert OrganizerNotice.run(later(7300)) == 0
  end

  test "switching it on leaves earlier answers of an anonymous poll out", %{project: project} do
    {poll, [first]} = open_poll!(project, 1, %{"anonymous" => true})
    answer!(poll, first)

    {:ok, poll} = Polls.update_poll(poll, %{"notify_organizers" => false})
    {:ok, _} = Polls.update_poll(poll, %{"notify_organizers" => true})

    assert OrganizerNotice.run() == 0
  end

  test "switching it on leaves earlier answers out", %{project: project} do
    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)

    {:ok, poll} = Polls.update_poll(poll, %{"notify_organizers" => false})
    {:ok, _} = Polls.update_poll(poll, %{"notify_organizers" => true})

    assert OrganizerNotice.run() == 0
  end

  test "answers given shortly before closing are still reported", %{project: project} do
    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)
    {:ok, _} = Polls.close_poll(poll)

    assert OrganizerNotice.run() == 1
  end

  test "an archived poll is quiet", %{project: project, user: user} do
    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)
    {:ok, closed} = Polls.close_poll(poll)
    {:ok, _} = Polls.archive_poll(closed)

    assert OrganizerNotice.run() == 0
    assert OrganizerNotice.deliver(poll.id, user.id, 1) == :skipped
  end

  test "waits while sending is held", %{project: project, user: user} do
    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)
    Sending.hold(nil, "ab12")

    assert OrganizerNotice.run() == 0

    assert {:snooze, 300} =
             perform_job(OrganizerNoticeWorker, %{
               "poll_id" => poll.id,
               "user_id" => user.id,
               "count" => 1
             })

    assert_no_email_sent()

    Sending.release()
    assert OrganizerNotice.run() == 1
  end

  test "the periodic run queues the emails", %{project: project} do
    {poll, [first]} = open_poll!(project, 1)
    answer!(poll, first)

    assert :ok = perform_job(OrganizerNoticeWorker, %{})
    assert length(notice_jobs()) == 1
  end

  test "a copy of a poll keeps the setting", %{project: project} do
    {poll, _} = open_poll!(project, 1)
    {:ok, copy} = Polls.copy_poll(poll)

    assert Repo.reload!(copy).notify_organizers
    assert is_nil(copy.organizers_notified_at)
  end

  test "a poll trashed before the update can be restored", %{project: project} do
    {:ok, poll} = Polls.create_poll(project.id, %{"title" => "Old draft"})
    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    :ok = Polls.delete_poll(poll)
    [%{id: id}] = Trash.list(project.id).data
    entry = Repo.get!(Keila.Trash.Entry, id)

    # An entry written before the update does not have the new columns.
    added = ["notify_organizers", "organizers_notified_at", "notice_pending"]

    tables =
      Enum.map(entry.snapshot["tables"], fn table ->
        Map.update!(table, "rows", fn rows -> Enum.map(rows, &Map.drop(&1, added)) end)
      end)

    entry |> Ecto.Changeset.change(snapshot: %{"tables" => tables}) |> Repo.update!()

    assert {:ok, _} = Trash.restore(project.id, entry.id)
    restored = Polls.get_poll(poll.id)
    refute restored.notify_organizers

    assert [%Participant{notice_pending: false}] = Polls.get_poll_participants(restored)
  end
end
