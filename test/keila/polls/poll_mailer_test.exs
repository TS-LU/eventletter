defmodule Keila.Polls.MailerTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Mailings.Message
  alias Keila.Polls
  alias Keila.Polls.{Mailer, Notification, NotificationWorker}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    sender = insert!(:mailings_sender, project_id: project.id)
    %{project: project, sender: sender}
  end

  defp at(days, hour) do
    DateTime.utc_now()
    |> DateTime.add(days * 86_400, :second)
    |> DateTime.truncate(:second)
    |> Map.merge(%{hour: hour, minute: 0, second: 0})
  end

  defp open_poll!(project, sender, n, attrs \\ %{}) do
    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Next board meeting",
            "time_zone" => "Europe/Luxembourg",
            "location" => "Clubhouse",
            "sender_id" => sender.id,
            "closes_at" => at(5, 12),
            "options" => [
              %{"starts_at" => at(10, 18)},
              %{"starts_at" => at(11, 18), "ends_at" => at(11, 20)}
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

  defp run_all(poll) do
    from(n in Notification, where: n.poll_id == ^poll.id and n.state == :pending)
    |> Repo.all()
    |> Enum.each(&perform_job(NotificationWorker, %{"notification_id" => &1.id}))
  end

  defp notifications(poll, kind) do
    from(n in Notification, where: n.poll_id == ^poll.id and n.kind == ^kind) |> Repo.all()
  end

  test "invitations go once to everyone not invited yet", %{project: project, sender: sender} do
    {poll, _} = open_poll!(project, sender, 3)

    assert length(Mailer.uninvited(poll)) == 3
    assert {:ok, 3} = Mailer.send_invitations(poll)
    assert Mailer.uninvited(poll) == []
    assert {:ok, 0} = Mailer.send_invitations(poll)
    assert length(notifications(poll, :invitation)) == 3

    # A contact added later gets only their own invitation.
    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    assert {:ok, 1} = Mailer.send_invitations(poll)
    assert length(notifications(poll, :invitation)) == 4
    ids = Enum.map(notifications(poll, :invitation), & &1.id)
    jobs = all_enqueued(worker: NotificationWorker)
    assert Enum.sort(Enum.map(jobs, & &1.args["notification_id"])) == Enum.sort(ids)
  end

  test "a poll invitation stops after an address change", %{project: project} do
    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})
    {poll, [participant]} = open_poll!(project, sender, 1)
    {:ok, 1} = Mailer.send_invitations(poll)
    run_all(poll)
    [notification] = notifications(poll, :invitation)
    message = Repo.get!(Message, notification.message_id)
    message |> Ecto.Changeset.change(status: :queued) |> Repo.update!()
    contact = Keila.Contacts.get_project_contact(project.id, participant.contact_id)
    contact |> Ecto.Changeset.change(email: "new-" <> contact.email) |> Repo.update!()

    assert {:cancel, :recipient_changed} =
             perform_job(Keila.Mailings.DeliveryWorker, %{"message_id" => message.id})

    refute_received {:email, _}
  end

  test "the invitation has the dates and the personal link", %{
    project: project,
    sender: sender
  } do
    {poll, [participant]} = open_poll!(project, sender, 1, %{"language" => "de"})
    {:ok, 1} = Mailer.send_invitations(poll)
    run_all(poll)

    [notification] = notifications(poll, :invitation)
    assert notification.state == :sent
    message = Repo.get!(Message, notification.message_id)
    assert message.subject == "Terminumfrage: Next board meeting"
    assert message.text_body =~ Polls.answer_url(participant)
    assert message.text_body =~ "Clubhouse"
    assert message.text_body =~ "Hallo Person"
    refute message.html_body =~ "unsubscribe.invalid"
  end

  test "no invitations for a draft or without sender", %{project: project, sender: sender} do
    {:ok, draft} = Polls.create_poll(project.id, %{"title" => "Draft", "sender_id" => sender.id})
    assert {:error, :poll_not_open} = Mailer.send_invitations(draft)

    {poll, _} = open_poll!(project, sender, 1)
    {:ok, poll} = Polls.update_poll(poll, %{"sender_id" => nil})
    assert {:error, :no_sender} = Mailer.send_invitations(poll)
  end

  test "the reminder goes 48 hours before closing to people without an answer", %{
    project: project,
    sender: sender
  } do
    {poll, [p1, _p2]} = open_poll!(project, sender, 2)
    {:ok, 2} = Mailer.send_invitations(poll)
    [option | _] = poll.options
    {:ok, _} = Polls.answer(p1, %{to_string(option.id) => "yes"})

    # Not due yet.
    assert Mailer.run_reminders(DateTime.add(poll.closes_at, -72 * 3600)) == 0

    due = DateTime.add(poll.closes_at, -47 * 3600)
    assert Mailer.run_reminders(due) == 1
    assert Mailer.run_reminders(due) == 0
    assert length(notifications(poll, :reminder)) == 1
  end

  test "no reminder when reminders are off", %{project: project, sender: sender} do
    {poll, _} = open_poll!(project, sender, 1, %{"reminders_enabled" => false})
    {:ok, 1} = Mailer.send_invitations(poll)
    assert Mailer.run_reminders(DateTime.add(poll.closes_at, -3600)) == 0
  end

  test "a reminder is skipped when the person answered meanwhile", %{
    project: project,
    sender: sender
  } do
    {poll, [p1]} = open_poll!(project, sender, 1)
    {:ok, 1} = Mailer.send_invitations(poll)
    run_all(poll)
    assert Mailer.run_reminders(DateTime.add(poll.closes_at, -47 * 3600)) == 1

    [option | _] = poll.options
    {:ok, _} = Polls.answer(p1, %{to_string(option.id) => "no"})
    run_all(poll)

    assert [%Notification{state: :skipped}] = notifications(poll, :reminder)
  end

  test "people invited after the reminder was due get no reminder", %{
    project: project,
    sender: sender
  } do
    {poll, _} = open_poll!(project, sender, 1, %{"closes_at" => at(1, 12)})
    {:ok, 1} = Mailer.send_invitations(poll)
    assert Mailer.run_reminders() == 0
  end

  describe "remind now" do
    test "reminds people without an answer once per day", %{project: project, sender: sender} do
      {poll, [p1, _p2, _p3]} = open_poll!(project, sender, 3)
      {:ok, 3} = Mailer.send_invitations(poll)
      [option | _] = poll.options
      {:ok, _} = Polls.answer(p1, %{to_string(option.id) => "yes"})

      now = DateTime.utc_now()
      assert length(Mailer.manual_reminder_recipients(poll, now)) == 2
      assert {:ok, 2} = Mailer.remind_now(poll, now)
      assert Mailer.manual_reminder_recipients(poll, now) == []
      assert {:ok, 0} = Mailer.remind_now(poll, now)

      tomorrow = DateTime.add(now, 86_400, :second)
      assert {:ok, 2} = Mailer.remind_now(poll, tomorrow)
      assert length(notifications(poll, :manual_reminder)) == 4
    end

    test "the manual reminder is the normal reminder email", %{project: project, sender: sender} do
      {poll, [participant]} = open_poll!(project, sender, 1)
      {:ok, 1} = Mailer.send_invitations(poll)
      {:ok, 1} = Mailer.remind_now(poll)
      run_all(poll)

      [notification] = notifications(poll, :manual_reminder)
      assert notification.state == :sent
      message = Repo.get!(Message, notification.message_id)
      assert message.text_body =~ Polls.answer_url(participant)
    end

    test "nobody is reminded for a closed poll or without sender", %{
      project: project,
      sender: sender
    } do
      {poll, _} = open_poll!(project, sender, 1)
      {:ok, 1} = Mailer.send_invitations(poll)
      {:ok, no_sender} = Polls.update_poll(poll, %{"sender_id" => nil})
      assert {:error, :no_sender} = Mailer.remind_now(no_sender)

      {:ok, closed} = Polls.close_poll(poll, nil)
      assert {:error, :poll_not_open} = Mailer.remind_now(closed)
    end
  end

  describe "date fixed" do
    test "tells every invited person the date, with a calendar file", %{
      project: project,
      sender: sender
    } do
      {poll, _} = open_poll!(project, sender, 2, %{"language" => "de"})
      {:ok, 2} = Mailer.send_invitations(poll)
      run_all(poll)
      [_, option] = poll.options
      {:ok, closed} = Polls.close_poll(poll, option.id)

      assert {:ok, 2} = Mailer.send_date_fixed(Polls.get_poll(closed.id))
      assert {:ok, 0} = Mailer.send_date_fixed(Polls.get_poll(closed.id))
      run_all(poll)

      [notification | _] = notifications(poll, :date_fixed)
      assert notification.state == :sent
      message = Repo.get!(Message, notification.message_id)
      assert message.subject == "Termin steht fest: Next board meeting"
      assert message.text_body =~ "Clubhouse"

      [attachment] =
        from(a in Keila.Mailings.MessageAttachment, where: a.message_id == ^message.id)
        |> Repo.all()

      assert attachment.content_type =~ "text/calendar"
      assert attachment.data =~ "BEGIN:VCALENDAR"
      assert attachment.data =~ "Next board meeting"

      assert {:ok, [%Swoosh.Attachment{filename: "date.ics"}]} =
               Keila.Events.message_attachments(message.id)
    end

    test "a changed date is sent again, an outdated one is skipped", %{
      project: project,
      sender: sender
    } do
      {poll, _} = open_poll!(project, sender, 1)
      {:ok, 1} = Mailer.send_invitations(poll)
      run_all(poll)
      [first, second] = poll.options

      {:ok, closed} = Polls.close_poll(poll, first.id)
      {:ok, 1} = Mailer.send_date_fixed(Polls.get_poll(closed.id))
      {:ok, closed} = Polls.close_poll(Polls.get_poll(closed.id), second.id)
      {:ok, 1} = Mailer.send_date_fixed(Polls.get_poll(closed.id))
      run_all(poll)

      states = notifications(poll, :date_fixed) |> Enum.map(& &1.state) |> Enum.sort()
      assert states == [:sent, :skipped]
    end

    test "people who were told an earlier date get the changed date", %{
      project: project,
      sender: sender
    } do
      {poll, _} = open_poll!(project, sender, 1, %{"language" => "de"})
      {:ok, 1} = Mailer.send_invitations(poll)
      [first, second] = poll.options

      {:ok, closed} = Polls.close_poll(poll, first.id)
      {:ok, 1} = Mailer.send_date_fixed(Polls.get_poll(closed.id))
      run_all(poll)

      {:ok, closed} = Polls.close_poll(Polls.get_poll(closed.id), second.id)
      {:ok, 1} = Mailer.send_date_fixed(Polls.get_poll(closed.id))
      run_all(poll)

      [changed] = notifications(poll, :date_changed)
      assert changed.state == :sent
      message = Repo.get!(Message, changed.message_id)
      assert message.subject == "Neuer Termin: Next board meeting"
      assert message.text_body =~ "der Termin geändert"
      assert {:ok, [%Swoosh.Attachment{}]} = Keila.Events.message_attachments(message.id)
    end

    test "going back to an earlier date sends it again", %{project: project, sender: sender} do
      {poll, _} = open_poll!(project, sender, 1, %{"language" => "de"})
      {:ok, 1} = Mailer.send_invitations(poll)
      [a, b] = poll.options

      fix = fn option ->
        {:ok, closed} = Polls.close_poll(Polls.get_poll(poll.id), option.id)
        result = Mailer.send_date_fixed(Polls.get_poll(closed.id))
        run_all(poll)
        result
      end

      assert {:ok, 1} = fix.(a)
      assert {:ok, 0} = fix.(a)
      assert {:ok, 1} = fix.(b)
      assert {:ok, 1} = fix.(a)

      sent =
        from(n in Notification,
          where: n.poll_id == ^poll.id and n.kind in [:date_fixed, :date_changed],
          order_by: [asc: n.inserted_at, asc: n.id],
          select: {n.kind, n.state, n.message_id}
        )
        |> Repo.all()

      assert [{:date_fixed, :sent, _}, {:date_changed, :sent, _}, {:date_changed, :sent, last}] =
               sent

      ics =
        from(a in Keila.Mailings.MessageAttachment, where: a.message_id == ^last, select: a.data)
        |> Repo.one()

      start = Calendar.strftime(a.starts_at, "%Y%m%dT%H%M%S")
      assert ics =~ start
    end
  end
end
