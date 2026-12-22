defmodule Keila.PollsAnonymityTest do
  @moduledoc """
  In an anonymous poll the database must not say who answered what: neither
  through times, the order of the rows, the writing transaction nor the
  personal link in a stored email.
  """
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Mailings.{DeliveryWorker, Message}
  alias Keila.Polls
  alias Keila.Polls.{AnswerLink, Mailer, Notification, NotificationWorker}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  defp at(days) do
    DateTime.utc_now()
    |> DateTime.add(days * 86_400, :second)
    |> DateTime.truncate(:second)
  end

  defp open_with!(project, n, attrs \\ %{"anonymous" => true}) do
    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Next board meeting",
            "time_zone" => "Europe/Luxembourg",
            "options" => [%{"starts_at" => at(10)}, %{"starts_at" => at(11)}]
          },
          attrs
        )
      )

    contacts = insert_n!(:contact, n, fn _ -> [project_id: project.id] end)
    {:ok, ^n} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    {poll, Polls.get_poll_participants(poll)}
  end

  defp ids(poll), do: Enum.map(poll.options, &to_string(&1.id))

  # Everybody answers both dates, one after the other.
  defp answer_in_turn(poll, participants) do
    [a, b] = ids(poll)

    Enum.map(participants, fn participant ->
      {:ok, participant} = Polls.answer(participant, %{a => "yes", b => "no"})
      participant
    end)
  end

  defp ballot_key(participant),
    do: Keila.PersonalLinks.hmac("poll-ballot", participant.id, 0)

  defp vote_rows(poll) do
    {:ok, id} = Polls.Poll.Id.dump(poll.id)

    Repo.query!(
      "SELECT id, ballot_key, option_id, answer, inserted_at, updated_at, xmin::text " <>
        "FROM poll_votes WHERE poll_id = $1 ORDER BY id",
      [id]
    ).rows
  end

  defp times(rows), do: rows |> Enum.flat_map(&Enum.slice(&1, 4, 2)) |> Enum.uniq()
  defp ballots(rows), do: rows |> Enum.map(&Enum.slice(&1, 1, 3)) |> Enum.sort()

  describe "stored anonymous answers" do
    test "carry no time of the answer", %{project: project} do
      {poll, participants} = open_with!(project, 3)
      # Times are stored to the second: keep the poll apart from the answers
      created = DateTime.add(poll.inserted_at, -86_400, :second)
      poll = poll |> Ecto.Changeset.change(inserted_at: created) |> Repo.update!()
      answer_in_turn(poll, participants)

      assert times(vote_rows(poll)) == [DateTime.to_naive(poll.inserted_at)]
    end

    test "are not numbered in the order of the answers", %{project: project} do
      {poll, participants} = open_with!(project, 12)
      answered = answer_in_turn(poll, participants)

      order_of_answers = Enum.map(answered, &ballot_key/1)
      order_of_rows = poll |> vote_rows() |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq()

      # 12 ballots in the order of the answers by chance: 1 in 479 million
      assert Enum.sort(order_of_rows) == Enum.sort(order_of_answers)
      refute order_of_rows == order_of_answers
    end

    test "were all written by the same transaction", %{project: project} do
      {poll, participants} = open_with!(project, 3)
      answer_in_turn(poll, participants)

      assert [_one] = poll |> vote_rows() |> Enum.map(&List.last/1) |> Enum.uniq()
    end

    test "can still be changed and counted", %{project: project} do
      {poll, participants} = open_with!(project, 4)
      [a, b] = ids(poll)
      [p1, p2, p3, _p4] = answer_in_turn(poll, participants)

      {:ok, _} = Polls.answer(p2, %{a => "maybe"})
      {:ok, _} = Polls.answer(p3, %{a => "", b => ""})

      assert Polls.answers_of(p1) == %{a => :yes, b => :no}
      assert Polls.answers_of(p2) == %{a => :maybe, b => :no}
      assert Polls.answers_of(p3) == %{}
      assert length(vote_rows(poll)) == 6

      # Counted once the poll is closed
      {:ok, poll} = Polls.close_poll(poll)
      assert Polls.totals(poll)[a] == %{yes: 2, maybe: 1, no: 0}
      assert Polls.totals(poll)[b] == %{yes: 0, maybe: 0, no: 3}
    end

    test "of another poll are left alone", %{project: project} do
      {named, [n1]} = open_with!(project, 1, %{})
      {anonymous, [a1]} = open_with!(project, 1)
      answer_in_turn(named, [n1])
      before = vote_rows(named)

      answer_in_turn(anonymous, [a1])

      assert vote_rows(named) == before
      assert length(vote_rows(anonymous)) == 2
    end
  end

  describe "emails of an anonymous poll" do
    setup %{project: project} do
      sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})

      {poll, [participant]} =
        open_with!(project, 1, %{"anonymous" => true, "sender_id" => sender.id})

      {:ok, 1} = Mailer.send_invitations(poll)
      [notification] = Repo.all(Notification)
      :ok = perform_job(NotificationWorker, %{"notification_id" => notification.id})
      message = Repo.get!(Message, Repo.get!(Notification, notification.id).message_id)
      %{poll: poll, participant: participant, message: message}
    end

    defp stored_row(message) do
      {:ok, id} = Message.Id.dump(message.id)

      [[row]] =
        Repo.query!("SELECT row_to_json(m)::text FROM messages m WHERE id = $1", [id]).rows

      row
    end

    defp send_it(message) do
      message |> Ecto.Changeset.change(status: :queued) |> Repo.update!()
      perform_job(DeliveryWorker, %{"message_id" => message.id})
    end

    test "are stored without the personal link", %{participant: p, message: message} do
      row = stored_row(message)

      refute row =~ Polls.answer_link_hmac(p.id, p.link_version)
      refute row =~ "/p/#{p.id}/"
      assert message.text_body =~ AnswerLink.placeholder(1)
      assert message.html_body =~ AnswerLink.placeholder(1)
    end

    test "are sent with it", %{participant: p, message: message} do
      assert :ok = send_it(message)

      assert_received {:email, email}
      assert email.text_body =~ Polls.answer_url(p)
      assert email.html_body =~ Polls.answer_url(p)
      refute email.html_body =~ "answer-link.invalid"
      refute stored_row(message) =~ "/p/#{p.id}/"
    end

    test "keep a link revoked that was revoked before sending",
         %{participant: p, message: message} do
      old_url = Polls.answer_url(p)
      {:ok, revoked} = Polls.revoke_answer_link(p)

      assert :ok = send_it(message)

      assert_received {:email, email}
      assert email.text_body =~ old_url
      refute email.text_body =~ Polls.answer_url(revoked)
    end
  end

  describe "the migration" do
    defp statements do
      module = Keila.Repo.Migrations.PollsUnlinkAnonymousAnswers

      unless Code.ensure_loaded?(module) do
        "priv/repo/migrations/*_polls_unlink_anonymous_answers.exs"
        |> Path.wildcard()
        |> Enum.each(&Code.require_file/1)
      end

      apply(module, :statements, [])
    end

    # As version 0.5.7 stored them: the time of the answer, rows in the order
    # of the answers.
    defp as_stored_before(poll) do
      {:ok, id} = Polls.Poll.Id.dump(poll.id)

      Repo.query!(
        "UPDATE poll_votes SET inserted_at = now() + id * interval '1 minute', " <>
          "updated_at = now() + id * interval '1 minute' WHERE poll_id = $1",
        [id]
      )
    end

    test "keeps every answer and removes times, order and links", %{project: project} do
      sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})

      {anonymous, participants} =
        open_with!(project, 12, %{"anonymous" => true, "sender_id" => sender.id})

      {named, [n1]} = open_with!(project, 1, %{"sender_id" => sender.id})
      answered = answer_in_turn(anonymous, participants)
      answer_in_turn(named, [n1])
      as_stored_before(anonymous)
      as_stored_before(named)

      # Emails as they were stored: with the link in them
      [p | _] = participants

      [anonymous_mail, named_mail] =
        for participant <- [p, n1] do
          url = Polls.answer_url(participant)

          message =
            insert!(:message,
              project_id: project.id,
              text_body: "Answer: #{url}\nThank you",
              html_body: ~s(<a href="#{url}">Answer</a>)
            )

          insert_notification!(participant, message)
          {message, url}
        end

      before = vote_rows(anonymous)
      named_before = vote_rows(named)

      Enum.each(statements(), &Repo.query!/1)

      rows = vote_rows(anonymous)
      assert ballots(rows) == ballots(before)
      assert times(rows) == [DateTime.to_naive(anonymous.inserted_at)]
      order_of_rows = rows |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq()
      refute order_of_rows == Enum.map(answered, &ballot_key/1)
      assert Polls.answers_of(p) == Map.new(ids(anonymous) |> Enum.zip([:yes, :no]))
      assert vote_rows(named) == named_before

      {message, url} = anonymous_mail
      message = Repo.get!(Message, message.id)
      assert message.text_body == "Answer: #{AnswerLink.placeholder(1)}\nThank you"
      assert message.html_body == ~s(<a href="#{AnswerLink.placeholder(1)}">Answer</a>)
      # Still usable: the link comes back when the email is sent
      assert {:ok, %{text_body: text}} = AnswerLink.fill(message)
      assert text =~ url

      {message, url} = named_mail
      assert Repo.get!(Message, message.id).text_body =~ url
    end

    defp insert_notification!(participant, message) do
      %{
        project_id: participant.project_id,
        poll_id: participant.poll_id,
        participant_id: participant.id,
        kind: :invitation
      }
      |> Notification.creation_changeset()
      |> Ecto.Changeset.put_change(:message_id, message.id)
      |> Repo.insert!()
    end
  end
end
