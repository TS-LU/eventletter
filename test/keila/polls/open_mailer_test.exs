defmodule Keila.Polls.OpenMailerTest do
  @moduledoc "Emails to people who answered an open date poll, their limits and their deletion."
  use Keila.DataCase, async: false
  use Oban.Testing, repo: Keila.Repo
  import ExUnit.CaptureLog
  import Keila.OpenPollsTestHelper
  import Swoosh.TestAssertions

  alias Keila.Mailings.{DeliveryWorker, Message, MessageAttachment}
  alias Keila.Polls

  alias Keila.Polls.{
    Open,
    OpenAnswerLink,
    OpenMailer,
    OpenMailWorker,
    OpenNotification,
    OpenResponse,
    OpenSend
  }

  @email "zoe@example.org"

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    open_polls_ready!(project)
    %{project: project, user: user}
  end

  defp answer!(poll, attrs \\ %{}),
    do: respond!(poll, "Zenobia", Map.merge(%{"email" => @email, "wants_date" => "true"}, attrs))

  defp confirmed!(poll, attrs \\ %{}) do
    response = answer!(poll, attrs)
    :ok = Open.confirm_email(poll, response.id)
    Repo.reload!(response)
  end

  defp notification(response, kind),
    do: Repo.get_by(OpenNotification, response_id: response.id, kind: kind)

  # Runs the job that was queued for the email
  defp write(response, kind) do
    notification = notification(response, kind)
    args = %{"notification_id" => notification.id}
    assert_enqueued(worker: OpenMailWorker, args: args)
    result = perform_job(OpenMailWorker, args)
    message_id = Repo.reload!(notification).message_id
    {result, message_id && Repo.get!(Message, message_id)}
  end

  defp write!(response, kind) do
    {:ok, %Message{} = message} = write(response, kind)
    message
  end

  defp send!(message) do
    message |> Ecto.Changeset.change(status: :queued) |> Repo.update!()
    perform_job(DeliveryWorker, %{"message_id" => message.id})
  end

  defp sent!(message) do
    assert :ok = send!(message)
    assert_received {:email, email}
    email
  end

  defp fix!(poll, position \\ 0) do
    option = Enum.at(poll.options, position)
    {:ok, result} = Polls.fix_date(Polls.get_poll(poll.id), to_string(option.id), [], nil)
    result
  end

  defp stored_email(response), do: Repo.reload!(response).email
  defp hours(time, hours), do: DateTime.add(time, hours * 3600, :second)

  describe "the email with the link" do
    test "is stored without the link and what the person entered", %{project: project} do
      response = project |> open_poll!() |> answer!()
      message = write!(response, :link)

      key = Base.url_encode64(response.link_key, padding: false)
      stored = inspect(Map.from_struct(message), limit: :infinity, printable_limit: :infinity)
      refute stored =~ key
      refute stored =~ "Zenobia"
      assert message.html_body =~ OpenAnswerLink.placeholder()
      assert message.text_body =~ OpenAnswerLink.placeholder()
      assert message.recipient_email == @email
      assert is_nil(message.contact_id)
    end

    test "has the link when it is sent, also on a second try", %{project: project} do
      response = project |> open_poll!() |> answer!()
      message = write!(response, :link)
      url = Open.email_url(response)

      for _ <- 1..2 do
        email = sent!(message)
        assert email.html_body =~ url
        assert email.text_body =~ url
        # The one on the page is never in an email
        refute email.text_body =~ Open.answer_url(response)
        refute email.html_body =~ OpenAnswerLink.placeholder()
        refute Repo.reload!(message).html_body =~ url
      end
    end

    test "loads nothing from outside and has no unsubscribe link", %{project: project} do
      email = project |> open_poll!() |> answer!() |> write!(:link) |> sent!()
      refute email.html_body =~ "<img"
      refute Enum.any?(email.headers, fn {name, _} -> name =~ ~r/unsubscribe/i end)
      refute email.html_body =~ "Zenobia"
      assert email.text_body =~ "This was not me"
      assert email.text_body =~ "after 48 hours"

      own = KeilaWeb.Endpoint.url()

      for [_, url] <- Regex.scan(~r/(?:href|src)="(https?:[^"]+)"/, email.html_body),
          do: assert(String.starts_with?(url, own))
    end

    test "is not linked to a contact with the same address", %{project: project} do
      contact =
        insert!(:contact, project_id: project.id, email: @email, first_name: "Privatename")

      message = project |> open_poll!() |> answer!() |> write!(:link)
      assert is_nil(message.contact_id)
      email = sent!(message)
      refute inspect(email) =~ "Privatename"
      refute Repo.exists?(from(m in Message, where: m.contact_id == ^contact.id))
    end

    test "is not sent when the answer is deleted while it waits", %{project: project} do
      poll = open_poll!(project)

      # Before it is written
      response = answer!(poll)
      notification = notification(response, :link)
      :ok = Open.delete_response(poll, response.id)
      assert :ok = perform_job(OpenMailWorker, %{"notification_id" => notification.id})
      assert Repo.aggregate(Message, :count) == 0

      # And after that
      response = answer!(poll)
      message = write!(response, :link)
      :ok = Open.delete_response(poll, response.id)
      refute Repo.reload(message)
      perform_job(DeliveryWorker, %{"message_id" => message.id})
      assert_no_email_sent()
    end

    test "waits during maintenance", %{project: project} do
      response = project |> open_poll!() |> answer!()
      {:ok, _} = Keila.Operations.Maintenance.enable("Update", 300, "test")
      assert {{:snooze, _}, nil} = write(response, :link)
    end

    test "shows a title with markup as text", %{project: project} do
      poll = open_poll!(project, %{"title" => ~s(<a href="https://x.example">Hike</a>)})
      email = poll |> answer!() |> write!(:link) |> sent!()
      refute email.html_body =~ ~s(<a href="https://x.example")
    end

    test "that comes back after its deletion changes nothing", %{project: project} do
      poll = open_poll!(project)
      response = answer!(poll)
      message = write!(response, :link)
      :ok = Open.delete_response(poll, response.id)

      for fun <- [
            &Keila.Mailings.handle_message_hard_bounce/2,
            &Keila.Mailings.handle_message_soft_bounce/2
          ],
          do: fun.(message.id, %{})
    end

    test "is not written twice", %{project: project} do
      response = project |> open_poll!() |> answer!()
      message = write!(response, :link)
      assert write!(response, :link).id == message.id
      assert Repo.aggregate(OpenSend, :count) == 1
    end
  end

  describe "the email with the date" do
    test "goes only to confirmed addresses that asked for it", %{project: project} do
      poll = open_poll!(project, %{"online_meeting_url" => "https://meet.example.org/secret"})
      confirmed = confirmed!(poll)
      unconfirmed = answer!(poll)
      link_only = confirmed!(poll, %{"wants_date" => "false", "wants_link" => "true"})

      # Not needed any more once it was confirmed
      assert is_nil(stored_email(link_only))
      assert OpenMailer.date_recipient_count(poll) == 1
      assert %{informed: 1} = fix!(poll)
      refute notification(unconfirmed, :date)

      message = write!(confirmed, :date)
      assert is_nil(message.contact_id)
      email = sent!(message)
      assert email.subject =~ "Date fixed"
      refute email.text_body =~ "secret"
      assert [%{content_type: "text/calendar", data: data}] = email.attachments
      refute data =~ "secret"

      # The address and the email go with the next run
      :ok = Open.purge()
      assert is_nil(stored_email(confirmed))
      refute Repo.reload(message)
      assert Repo.aggregate(MessageAttachment, :count) == 0
      assert stored_email(unconfirmed) == @email
    end

    test "is also sent when the poll is closed with a date", %{project: project} do
      poll = open_poll!(project)
      response = confirmed!(poll)
      {:ok, _} = Polls.close_poll(poll, to_string(hd(poll.options).id))
      assert %Message{} = write!(response, :date)

      without = open_poll!(project)
      response = confirmed!(without)
      {:ok, _} = Polls.close_poll(without)
      refute notification(response, :date)
    end

    test "comes at once when the address is confirmed after the date", %{project: project} do
      poll = open_poll!(project)
      response = answer!(poll)
      assert %{informed: 0} = fix!(poll)
      :ok = Open.confirm_email(poll, response.id)
      assert %Message{} = write!(response, :date)
    end

    test "names the date that is valid when it is sent", %{project: project} do
      poll = open_poll!(project)
      response = confirmed!(poll)
      fix!(poll, 0)
      first = write!(response, :date)

      assert %{informed: 1} = fix!(poll, 1)
      refute Repo.reload(first)
      second = write!(response, :date)
      refute second.text_body == first.text_body
      sent!(second)

      # Who has got it is not told again
      assert %{informed: 0} = fix!(poll, 2)
      :ok = Open.purge()
      assert %{informed: 0} = fix!(poll, 0)
    end
  end

  describe "deletion" do
    test "an address without a confirmation goes after 48 hours", %{project: project} do
      response = project |> open_poll!() |> answer!()
      message = write!(response, :link)

      :ok = Open.purge(response.inserted_at |> hours(48) |> DateTime.add(-1))
      assert stored_email(response) == @email

      :ok = Open.purge(hours(response.inserted_at, 48))
      assert %{email: nil, wants_date: false, name: "Zenobia"} = Repo.reload!(response)
      refute Repo.reload(message)
    end

    test "an address is not used after its time, also when it is still stored", %{
      project: project
    } do
      response = project |> open_poll!() |> answer!()
      notification = notification(response, :link)
      assert :ok = OpenMailer.deliver(notification.id, hours(response.inserted_at, 48))
      assert is_nil(Repo.reload!(notification).message_id)
    end

    test "14 days after the end, or with the answers", %{project: project} do
      for {retention, days} <- [{30, 14}, {7, 7}] do
        poll = open_poll!(project, %{}, %{"retention_days" => retention})
        response = confirmed!(poll)
        until = poll |> Open.ended_at() |> hours(24 * days)

        :ok = Open.purge(DateTime.add(until, -1))
        assert stored_email(response) == @email
        :ok = Open.purge(until)
        response = Repo.reload(response)
        if retention == 30, do: assert(is_nil(response.email)), else: assert(is_nil(response))
      end
    end

    test "without a time to keep answers only the link can be asked for", %{project: project} do
      poll = open_poll!(project, %{}, %{"retention_days" => 0})
      attrs = %{"name" => "A", "answers" => %{}, "email" => @email}
      assert {:error, :invalid_answer} = Open.respond(poll, Map.put(attrs, "wants_date", "true"))
      assert {:ok, response} = Open.respond(poll, Map.put(attrs, "wants_link", "true"))
      message = write!(response, :link)

      :ok = Open.purge(Open.ended_at(poll))
      refute Repo.reload(response)
      refute Repo.reload(message)
    end

    test "emails go once they were sent, addresses when one failed", %{project: project} do
      poll = open_poll!(project)
      sent = answer!(poll)
      message = write!(sent, :link)
      sent!(message)
      failed = answer!(poll)
      failed |> write!(:link) |> Ecto.Changeset.change(status: :failed) |> Repo.update!()

      :ok = Open.purge()
      assert Repo.aggregate(Message, :count) == 0
      assert stored_email(sent) == @email
      assert is_nil(stored_email(failed))
    end

    test "all answers with their emails", %{project: project} do
      poll = open_poll!(project)
      poll |> answer!() |> write!(:link)
      assert {:ok, _} = Open.delete_all_responses(poll)
      assert Repo.aggregate(Message, :count) == 0
      assert Repo.aggregate(OpenResponse, :count) == 0
    end

    test "an address that is kept a day too long is noticed", %{project: project} do
      response = project |> open_poll!() |> confirmed!()

      due =
        Open.address_until(Polls.get_poll(response.poll_id), %{settings() | retention_days: 30})

      refute Open.overdue?(hours(due, 23))
      assert Open.overdue?(hours(due, 25))
      assert Open.overdue_count(hours(due, 25)) == 1
    end

    defp settings, do: %Keila.Polls.OpenSettings{}
  end

  describe "limits" do
    test "three emails to an address in a day, of either kind", %{project: project} do
      poll = open_poll!(project)
      waiting = confirmed!(poll)
      for _ <- 1..3, do: poll |> answer!() |> write!(:link)

      log =
        capture_log(fn ->
          fourth = answer!(poll)
          assert {:ok, nil} = write(fourth, :link)
          assert is_nil(stored_email(fourth))

          # The date is not lost, it comes later
          fix!(poll)
          assert {{:snooze, _}, nil} = write(waiting, :date)
        end)

      assert log =~ "limit for one address reached"
      refute log =~ @email
      assert stored_email(waiting) == @email

      notification = notification(waiting, :date)
      assert :ok = OpenMailer.deliver(notification.id, hours(DateTime.utc_now(), 24))
      assert Repo.reload!(notification).message_id
    end

    test "count other spellings of an address as the same one", %{project: project} do
      for spellings <- [
            ~w(ann@example.org Ann+1@example.org ann+2@example.org ann+a+b@example.org),
            ~w(bob@müller.invalid bob@xn--mller-kva.invalid bob+1@MÜLLER.invalid bob@müller.invalid),
            ~w(c.d@gmail.com cd@googlemail.com c.d+x@gmail.com cd@gmail.com)
          ] do
        poll = open_poll!(project)
        {first, [fourth]} = Enum.split(spellings, 3)

        for email <- first do
          message = poll |> answer!(%{"email" => email}) |> write!(:link)
          # Sent to the address as entered
          assert message.recipient_email == String.downcase(email)
        end

        capture_log(fn ->
          assert {:ok, nil} = poll |> answer!(%{"email" => fourth}) |> write(:link)
        end)
      end

      # Dots matter at other providers
      poll = open_poll!(project)

      for email <- ~w(e.f@example.org ef@example.org e.f@example.org ef@example.org),
          do: assert(%Message{} = poll |> answer!(%{"email" => email}) |> write!(:link))
    end

    test "count an address in all projects of the instance", %{project: project, user: user} do
      {:ok, other} = Keila.Projects.create_project(user.id, params(:project))
      open_polls_ready!(other)

      for _ <- 1..3, do: project |> open_poll!() |> answer!() |> write!(:link)

      capture_log(fn ->
        assert {:ok, nil} = other |> open_poll!() |> answer!() |> write(:link)
      end)
    end

    test "100 in an hour for a poll; the next one waits", %{project: project} do
      poll = open_poll!(project)
      now = DateTime.utc_now(:second)

      rows =
        for n <- 1..100,
            do: %{
              project_id: project.id,
              poll_id: poll.id,
              email_hash: <<n>>,
              inserted_at: now
            }

      Repo.insert_all(OpenSend, rows)
      response = answer!(poll)

      capture_log(fn -> assert {{:snooze, _}, nil} = write(response, :link) end)
      assert stored_email(response) == @email
      # Another poll is not held up
      assert %Message{} = project |> open_poll!() |> answer!() |> write!(:link)
    end

    test "the counter holds no address and is deleted within a day", %{project: project} do
      project |> open_poll!() |> answer!() |> write!(:link)
      [send] = Repo.all(OpenSend)
      refute send.email_hash == :crypto.hash(:sha256, @email)

      :ok = Open.purge(hours(send.inserted_at, 22))
      assert Repo.aggregate(OpenSend, :count) == 1
      :ok = Open.purge(hours(send.inserted_at, 23))
      assert Repo.aggregate(OpenSend, :count) == 0
    end
  end

  test "neither address nor key is in the log", %{project: project} do
    poll = open_poll!(project)
    level = Logger.level()
    Logger.configure(level: :debug)
    on_exit(fn -> Logger.configure(level: level) end)

    log =
      capture_log([level: :debug], fn ->
        response = answer!(poll)
        write!(response, :link)
        :ok = Open.confirm_email(poll, response.id)
        fix!(poll)
        write!(response, :date)
        :ok = Open.purge()
      end)

    refute log =~ @email
    refute log =~ "Zenobia"
    assert log =~ "poll_open_responses"
  end
end
