defmodule Keila.BouncesTest do
  use Keila.DataCase, async: false

  alias Keila.Bounces
  alias Keila.Bounces.Report
  alias Keila.Mailings.Message

  setup do
    previous = Application.get_env(:keila, Bounces, [])
    on_exit(fn -> Application.put_env(:keila, Bounces, previous) end)

    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    contact = insert!(:contact, project_id: project.id, email: "ana@example.org")

    message =
      insert!(:message,
        project_id: project.id,
        contact_id: contact.id,
        recipient_email: "ana@example.org",
        status: :sent
      )

    %{message: message, contact: contact}
  end

  # The form Postfix sends, with the headers of the returned email only.
  defp report(message_id, opts \\ []) do
    recipient = Keyword.get(opts, :recipient, "ana@example.org")
    action = Keyword.get(opts, :action, "failed")
    status = Keyword.get(opts, :status, "5.1.1")

    """
    From: MAILER-DAEMON@example.org
    To: sender@example.org
    Subject: Undelivered Mail Returned to Sender
    MIME-Version: 1.0
    Content-Type: multipart/report; report-type=delivery-status;
    \tboundary="BOUND"

    --BOUND
    Content-Type: text/plain; charset=us-ascii

    Sorry.

    --BOUND
    Content-Type: message/delivery-status

    Reporting-MTA: dns; mail.example.org

    Final-Recipient: rfc822; #{recipient}
    Action: #{action}
    Status: #{status}
    Diagnostic-Code: smtp; 550 5.1.1 unknown user

    --BOUND
    Content-Type: text/rfc822-headers

    From: sender@example.org
    X-Eventletter-Message: #{message_id}
    Subject: Invitation

    --BOUND--
    """
    |> String.replace("\n", "\r\n")
  end

  # Exchange returns the whole email as message/rfc822.
  defp report_with_email(message_id) do
    report(message_id)
    |> String.replace("Content-Type: text/rfc822-headers", "Content-Type: message/rfc822")
    |> String.replace("Subject: Invitation\r\n", "Subject: Invitation\r\n\r\nHello\r\n")
  end

  defp reload(message), do: Repo.get!(Message, message.id)

  test "a failed recipient marks the message, not the contact", %{message: m, contact: c} do
    assert 1 == Bounces.process(report(m.id))
    assert reload(m).hard_bounce_received_at
    assert Repo.get!(Keila.Contacts.Contact, c.id).status == :active

    assert [%{type: :hard_bounce, data: %{"source" => "imap"}}] =
             Keila.Tracking.get_contact_events(c.id)

    # a second time changes nothing
    assert 0 == Bounces.process(report(m.id))
  end

  test "reads the id from a returned whole email", %{message: m} do
    assert 1 == Bounces.process(report_with_email(m.id))
  end

  test "a final temporary failure is a soft bounce", %{message: m} do
    assert 1 == Bounces.process(report(m.id, status: "4.4.7"))
    assert reload(m).soft_bounce_received_at
    refute reload(m).hard_bounce_received_at
  end

  test "ignores delays, other recipients, unknown ids and other email", %{message: m} do
    assert 0 == Bounces.process(report(m.id, action: "delayed", status: "4.4.1"))
    assert 0 == Bounces.process(report(m.id, recipient: "other@example.org"))
    assert 0 == Bounces.process(report("mr_unknown"))
    assert 0 == Bounces.process("Subject: Hi\r\n\r\nX-Eventletter-Message: #{m.id}\r\n")
    assert 0 == Bounces.process("\0\0 not an email")
    refute reload(m).hard_bounce_received_at
  end

  test "an id that fits no message does not hold up the following emails", %{message: m} do
    huge = "nmr_" <> String.duplicate("Z", 20)
    assert 0 == Bounces.process(report(huge))
    assert 0 == Bounces.process(report("nmr_" <> String.duplicate("Z", 20_000)))

    use_mailbox(start_imap(%{1 => report(huge), 2 => report(m.id)}, self()))
    assert {:ok, 1} == Bounces.check()
  end

  test "goes on if the server does not hand out an email", %{message: m} do
    use_mailbox(start_imap(%{1 => :refused, 2 => report(m.id)}, self()))
    assert {:ok, 1} == Bounces.check()
  end

  test "leaves messages of senders with a webhook to the webhook", %{message: m, contact: c} do
    sender =
      insert!(:mailings_sender, project_id: m.project_id, config: %{type: "ses"})

    Repo.update!(Ecto.Changeset.change(m, sender_id: sender.id))

    assert 0 == Bounces.process(report(m.id))
    refute reload(m).hard_bounce_received_at

    Keila.Mailings.handle_message_hard_bounce(m.id, %{})
    assert Repo.get!(Keila.Contacts.Contact, c.id).status == :unreachable
  end

  test "custom headers cannot set the message id header" do
    assert {:error, _} = Keila.EmailHeader.validate("X-Eventletter-Message", "x")
  end

  test "report type of a Content-Type header" do
    assert Report.report_type?(
             "Content-Type: multipart/report;\r\n boundary=x; Report-Type=\"delivery-status\""
           )

    refute Report.report_type?(
             "Content-Type: multipart/report; report-type=disposition-notification"
           )

    refute Report.report_type?("Content-Type: text/plain")
  end

  test "reads a mailbox once and only downloads reports", %{message: m} do
    mails = %{
      3 => "Content-Type: text/plain\r\n\r\nprivate",
      7 => report(m.id)
    }

    port = start_imap(mails, self())

    Application.put_env(:keila, Bounces,
      host: "localhost",
      port: port,
      transport: :tcp,
      user: "bounce@example.org",
      password: ~S(pa"ss\word),
      folder: "Bounces"
    )

    assert {:ok, 1} == Bounces.check()
    assert reload(m).hard_bounce_received_at

    commands = received()
    assert ~S(LOGIN "bounce@example.org" "pa\"ss\\word") in commands
    assert ~S(EXAMINE "Bounces") in commands
    assert "UID FETCH 7 (BODY.PEEK[])" in commands
    refute "UID FETCH 3 (BODY.PEEK[])" in commands

    assert {:ok, 0} == Bounces.check()
    commands = received()
    assert "UID SEARCH UID 8:*" in commands
    refute Enum.any?(commands, &String.starts_with?(&1, "UID FETCH"))
  end

  test "a refused sign-in is reported without the password" do
    port = start_imap(%{}, self(), "NO")

    Application.put_env(:keila, Bounces,
      host: "localhost",
      port: port,
      transport: :tcp,
      user: "bounce@example.org",
      password: "wrong"
    )

    assert {:error, :login_failed} == Bounces.check()
  end

  test "does nothing without a mailbox" do
    Application.put_env(:keila, Bounces, [])
    assert {:ok, 0} == Bounces.check()
  end

  defp use_mailbox(port) do
    Application.put_env(:keila, Bounces,
      host: "localhost",
      port: port,
      transport: :tcp,
      user: "bounce@example.org",
      password: "secret"
    )
  end

  defp received(commands \\ []) do
    receive do
      {:imap, command} -> received([command | commands])
    after
      50 -> Enum.reverse(commands)
    end
  end

  # A very small IMAP server for the commands used.
  defp start_imap(mails, test, login \\ "OK") do
    {:ok, listen} = :gen_tcp.listen(0, [:binary, packet: :line, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(listen)
    start_supervised!({Task, fn -> accept(listen, mails, test, login) end}, id: port)
    port
  end

  defp accept(listen, mails, test, login) do
    {:ok, socket} = :gen_tcp.accept(listen)
    :gen_tcp.send(socket, "* OK ready\r\n")
    serve(socket, mails, test, login)
    accept(listen, mails, test, login)
  end

  defp serve(socket, mails, test, login) do
    with {:ok, "a1 " <> line} <- :gen_tcp.recv(socket, 0) do
      command = String.trim_trailing(line)
      send(test, {:imap, command})
      :gen_tcp.send(socket, respond(command, mails, login))
      serve(socket, mails, test, login)
    end
  end

  defp respond("LOGIN" <> _, _mails, login), do: "a1 #{login} done\r\n"

  defp respond("EXAMINE" <> _, _mails, _), do: "* OK [UIDVALIDITY 42] ok\r\na1 OK done\r\n"

  defp respond("UID SEARCH" <> _, mails, _),
    do: "* SEARCH #{mails |> Map.keys() |> Enum.sort() |> Enum.join(" ")}\r\na1 OK done\r\n"

  defp respond("UID FETCH " <> rest, mails, _) do
    {uid, query} = Integer.parse(rest)
    fetch_response(uid, query, mails[uid])
  end

  defp respond(_, _, _), do: "a1 OK done\r\n"

  defp fetch_response(_uid, _query, :refused), do: "a1 NO not available\r\n"

  defp fetch_response(uid, query, mail) do
    [headers, _] = String.split(mail, "\r\n\r\n", parts: 2)

    data =
      if query == " (BODY.PEEK[])",
        do: mail,
        else:
          (Regex.run(~r/Content-Type:[^\r]*(\r\n[ \t][^\r]*)*/, headers) |> hd()) <> "\r\n\r\n"

    "* 1 FETCH (UID #{uid} RFC822.SIZE #{byte_size(mail)} BODY[] {#{byte_size(data)}}\r\n" <>
      data <> ")\r\na1 OK done\r\n"
  end
end
