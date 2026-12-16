defmodule Keila.Mailings.DeliveryRetryTest do
  use Keila.DataCase, async: false
  use Keila.Repo
  use Oban.Testing, repo: Keila.Repo

  alias Keila.{Mailings, Projects}
  alias Keila.Mailings.{DeliveryRetry, DeliveryWorker}

  setup do
    _root = insert!(:group)
    user = insert!(:user)
    {:ok, project} = Projects.create_project(user.id, params(:project))

    %{project: project}
  end

  # A mail server that answers every recipient with `reply`.
  defp server(reply) do
    {:ok, listener} =
      :gen_tcp.listen(0, [:binary, packet: :line, active: false, reuseaddr: true])

    {:ok, port} = :inet.port(listener)
    pid = spawn_link(fn -> accept(listener, reply) end)
    on_exit(fn -> Process.exit(pid, :kill) end)
    port
  end

  defp accept(listener, reply) do
    case :gen_tcp.accept(listener) do
      {:ok, socket} ->
        :gen_tcp.send(socket, "220 test\r\n")
        talk(socket, reply)
        accept(listener, reply)

      _ ->
        :ok
    end
  end

  defp talk(socket, reply) do
    case :gen_tcp.recv(socket, 0, 5_000) do
      {:ok, "RCPT" <> _} ->
        :gen_tcp.send(socket, reply <> "\r\n")
        talk(socket, reply)

      {:ok, "QUIT" <> _} ->
        :gen_tcp.send(socket, "221 bye\r\n")
        :gen_tcp.close(socket)

      {:ok, _line} ->
        :gen_tcp.send(socket, "250 ok\r\n")
        talk(socket, reply)

      _ ->
        :gen_tcp.close(socket)
    end
  end

  defp queued_message(project, reply, fields \\ []) do
    sender =
      insert!(:mailings_sender,
        project_id: project.id,
        config: %Mailings.Sender.Config{
          type: "smtp",
          smtp_relay: "localhost",
          smtp_port: server(reply),
          smtp_tls_mode: "none"
        }
      )

    contact = insert!(:contact, project_id: project.id)

    insert!(
      :message,
      [
        project_id: project.id,
        sender_id: sender.id,
        contact_id: contact.id,
        recipient_email: contact.email,
        campaign_id: nil,
        status: :queued
      ] ++ fields
    )
  end

  defp deliver(message),
    do: perform_job(DeliveryWorker, %{"message_id" => message.id})

  test "a 4xx reply is tried again later", %{project: project} do
    message = queued_message(project, "451 try again later")

    assert :ok = deliver(message)

    message = Repo.reload!(message)
    assert %{status: :ready, send_attempts: 1, failed_at: nil} = message
    assert DateTime.diff(message.retry_at, DateTime.utc_now()) in 240..300
  end

  test "a 5xx reply is final", %{project: project} do
    message = queued_message(project, "550 no such user")

    assert {:cancel, _} = deliver(message)

    assert %{status: :failed, retry_at: nil, send_attempts: 0} = Repo.reload!(message)
  end

  test "after the last pause the message counts as failed", %{project: project} do
    tries = length(DeliveryRetry.pauses())
    message = queued_message(project, "451 try again later", send_attempts: tries)

    assert {:cancel, _} = deliver(message)

    assert %{status: :failed, send_attempts: ^tries} = Repo.reload!(message)
  end

  test "the pauses add up to about a day" do
    assert Enum.sum(DeliveryRetry.pauses()) in (22 * 60)..(25 * 60)
  end

  test "only 4xx replies of an SMTP server are temporary" do
    assert DeliveryRetry.temporary?({:send, {:temporary_failure, ~c"mx", "421 busy"}})
    assert DeliveryRetry.temporary?({:retries_exceeded, {:temporary_failure, ~c"mx", "452 full"}})

    refute DeliveryRetry.temporary?(
             {:retries_exceeded, {:temporary_failure, ~c"mx", :tls_failed}}
           )

    refute DeliveryRetry.temporary?({:no_more_hosts, {:permanent_failure, ~c"mx", "550 no"}})

    refute DeliveryRetry.temporary?(
             {:retries_exceeded, {:network_failure, ~c"mx", {:error, :timeout}}}
           )

    refute DeliveryRetry.temporary?(:timeout)
  end

  test "the scheduler leaves a waiting message until its time", %{project: project} do
    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})
    later = DateTime.utc_now() |> DateTime.add(1, :hour) |> DateTime.truncate(:second)

    message =
      insert!(:message,
        project_id: project.id,
        sender_id: sender.id,
        campaign_id: nil,
        status: :ready,
        retry_at: later
      )

    assert :ok = schedule_messages()
    assert Repo.reload!(message).status == :ready

    Repo.update!(Ecto.Changeset.change(message, retry_at: DateTime.add(later, -2, :hour)))
    assert :ok = schedule_messages()
    assert Repo.reload!(message).status == :queued
  end
end
