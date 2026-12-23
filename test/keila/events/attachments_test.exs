defmodule Keila.Events.AttachmentsTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  import Keila.EventsTestHelper

  alias Keila.Events
  alias Keila.Events.{Notification, NotificationWorker}
  alias Keila.Mailings.Message

  @pdf "%PDF-1.4\n1 0 obj << >> endobj\ntrailer << >>\n%%EOF\n"

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  defp upload(content, filename \\ "agenda.pdf") do
    path = Path.join(System.tmp_dir!(), "event-attachment-#{System.unique_integer([:positive])}")
    File.write!(path, content)
    on_exit(fn -> File.rm(path) end)
    %{path: path, filename: filename}
  end

  defp run_all(event_id) do
    from(n in Notification, where: n.event_id == ^event_id and n.state == :pending)
    |> Repo.all()
    |> Enum.each(&perform_job(NotificationWorker, %{"notification_id" => &1.id}))
  end

  test "adds a PDF and lists it without its content", %{project: project} do
    {event, _} = published_event!(project)

    assert {:ok, attachment} = Events.add_attachment(event, upload(@pdf), {:user, 1})
    assert attachment.filename == "agenda.pdf"
    assert attachment.byte_size == byte_size(@pdf)

    assert [listed] = Events.get_event_attachments(event)
    assert listed.data == nil
    assert Events.get_event_attachment(event, listed.id).data == @pdf
    assert Enum.any?(Events.get_audit_entries(event), &(&1.action == "attachment_added"))
  end

  test "rejects files that are not PDFs", %{project: project} do
    {event, _} = published_event!(project)
    assert {:error, :not_a_pdf} = Events.add_attachment(event, upload("hello"), {:user, 1})
  end

  test "cleans file names", %{project: project} do
    {event, _} = published_event!(project)

    assert {:ok, a} =
             Events.add_attachment(event, upload(@pdf, "../tmp/\"Agenda\"\n"), {:user, 1})

    assert a.filename == "Agenda.pdf"
  end

  test "limits the number of files", %{project: project} do
    {event, _} = published_event!(project)

    for _ <- 1..5, do: assert({:ok, _} = Events.add_attachment(event, upload(@pdf), :system))
    assert {:error, :too_many_files} = Events.add_attachment(event, upload(@pdf), :system)
  end

  test "limits the total size", %{project: project} do
    {event, _} = published_event!(project)
    big = @pdf <> :binary.copy("0", 6_000_000)

    assert {:ok, _} = Events.add_attachment(event, upload(big), :system)
    assert {:error, :too_large} = Events.add_attachment(event, upload(big), :system)
  end

  test "files cannot be changed on closed events", %{project: project} do
    {event, _} = published_event!(project)
    {:ok, a} = Events.add_attachment(event, upload(@pdf), :system)
    {:ok, event} = Events.archive_event(event, :system)

    assert {:error, :event_closed} = Events.add_attachment(event, upload(@pdf), :system)
    assert {:error, :event_closed} = Events.delete_attachment(event, a, :system)
  end

  test "invitations carry the PDF files, cancellations do not", %{project: project} do
    {event, _} = published_event!(project)
    {:ok, _} = Events.add_attachment(event, upload(@pdf), :system)
    run_all(event.id)

    invitation = Repo.one!(from n in Notification, where: n.kind == :invitation)
    message = Repo.get!(Message, invitation.message_id)
    assert message.text_body =~ "agenda.pdf"

    assert {:ok,
            [
              %Swoosh.Attachment{filename: "agenda.pdf", content_type: "application/pdf"} = file,
              %Swoosh.Attachment{filename: "event.ics"}
            ]} =
             Events.message_attachments(message.id)

    assert file.data == @pdf

    {:ok, event} = Events.cancel_event(event, {:user, 1})
    run_all(event.id)

    cancellation = Repo.one!(from n in Notification, where: n.kind == :cancellation)

    assert {:ok, [%Swoosh.Attachment{filename: "event.ics"}]} =
             Events.message_attachments(cancellation.message_id)
  end

  test "confirmation content lists only PDF files that are sent", %{project: project} do
    {event, [participant]} = published_event!(project)
    {:ok, file} = Events.add_attachment(event, upload(@pdf), :system)
    Events.send_confirmation(event, participant)
    run_all(event.id)

    confirmation = Repo.one!(from n in Notification, where: n.kind == :confirmation)
    message = Repo.get!(Message, confirmation.message_id)

    assert {:ok, [%Swoosh.Attachment{filename: "event.ics"}]} =
             Events.message_attachments(message.id)

    refute message.text_body =~ file.filename
    refute message.html_body =~ file.filename
  end

  test "other messages get no files", %{project: project} do
    {event, _} = published_event!(project)
    {:ok, _} = Events.add_attachment(event, upload(@pdf), :system)

    message = insert!(:message, project_id: project.id)
    assert {:ok, []} == Events.message_attachments(message.id)
  end

  test "a message keeps the files it was created with", %{project: project} do
    {event, _} = published_event!(project)
    {:ok, _} = Events.add_attachment(event, upload(@pdf), :system)
    run_all(event.id)

    message_id = Repo.one!(Notification).message_id

    # A file added later is not attached to the message that already exists
    {:ok, _} = Events.add_attachment(event, upload(@pdf, "later.pdf"), :system)

    assert {:ok, [%{filename: "agenda.pdf"}, %{filename: "event.ics"}]} =
             Events.message_attachments(message_id)
  end

  test "a file deleted before sending fails the delivery", %{project: project} do
    {event, _} = published_event!(project)
    {:ok, attachment} = Events.add_attachment(event, upload(@pdf), :system)
    run_all(event.id)

    message = Repo.get!(Message, Repo.one!(Notification).message_id)
    {:ok, _} = Events.delete_attachment(event, attachment, :system)

    assert {:error, :attachment_missing} = Events.message_attachments(message.id)

    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})

    message
    |> Ecto.Changeset.change(status: :queued, sender_id: sender.id)
    |> Repo.update!()

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:cancel, :attachment_missing} =
                 perform_job(Keila.Mailings.DeliveryWorker, %{"message_id" => message.id})
      end)

    assert log =~ message.id
    refute log =~ Repo.get!(Message, message.id).recipient_email

    refute_receive {:email, _}
    assert Repo.get!(Message, message.id).status == :failed
  end

  test "pruning message bodies removes the attachment rows", %{project: project} do
    {event, _} = published_event!(project)
    {:ok, _} = Events.add_attachment(event, upload(@pdf), :system)
    run_all(event.id)

    message = Repo.get!(Message, Repo.one!(Notification).message_id)
    old = DateTime.utc_now() |> DateTime.add(-400, :day) |> DateTime.truncate(:second)

    message
    |> Ecto.Changeset.change(status: :sent, updated_at: old)
    |> Repo.update!()

    Keila.Mailings.prune_messages()

    assert [] == Repo.all(from(a in Keila.Mailings.MessageAttachment))
  end

  test "the delivery worker attaches the files", %{project: project} do
    {event, _} = published_event!(project)
    {:ok, _} = Events.add_attachment(event, upload(@pdf), :system)
    run_all(event.id)

    message = Repo.get!(Message, Repo.one!(Notification).message_id)

    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})

    message
    |> Ecto.Changeset.change(status: :queued, sender_id: sender.id)
    |> Repo.update!()

    assert :ok = perform_job(Keila.Mailings.DeliveryWorker, %{"message_id" => message.id})

    assert_receive {:email,
                    %Swoosh.Email{
                      attachments: [%{filename: "agenda.pdf"}, %{filename: "event.ics"}]
                    }}
  end
end
