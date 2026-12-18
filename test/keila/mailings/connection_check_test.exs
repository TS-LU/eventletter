defmodule Keila.Mailings.ConnectionCheckTest do
  use Keila.DataCase, async: false

  alias Keila.Mailings.ConnectionCheck

  @port 2525

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{user: user, project: project}
  end

  defp form(config) do
    %{
      "name" => "Club",
      "from_email" => "club@example.org",
      "config" =>
        Map.merge(
          %{
            "type" => "smtp",
            "smtp_relay" => "127.0.0.1",
            "smtp_port" => "#{@port}",
            "smtp_tls_mode" => "none",
            "smtp_auth_method" => "password",
            "smtp_username" => "club",
            "smtp_password" => "secret"
          },
          config
        )
    }
  end

  # Answers like a mail server without encryption and closes after QUIT.
  defp fake_server(answer? \\ true) do
    {:ok, listen} =
      :gen_tcp.listen(@port, [:binary, packet: :line, active: false, reuseaddr: true])

    test = self()

    pid =
      spawn(fn ->
        {:ok, socket} = :gen_tcp.accept(listen, 5_000)

        if answer? do
          :ok = :gen_tcp.send(socket, "220 test ESMTP\r\n")
          serve(socket, test)
        else
          Process.sleep(5_000)
        end

        :gen_tcp.close(socket)
      end)

    on_exit(fn ->
      Process.exit(pid, :kill)
      :gen_tcp.close(listen)
    end)

    listen
  end

  defp serve(socket, test) do
    case :gen_tcp.recv(socket, 0, 5_000) do
      {:ok, "EHLO" <> _} ->
        :gen_tcp.send(socket, "250 test\r\n")
        serve(socket, test)

      {:ok, "QUIT" <> _} ->
        :gen_tcp.send(socket, "221 bye\r\n")

      {:ok, line} ->
        send(test, {:smtp_line, line})
        :gen_tcp.send(socket, "502 no\r\n")
        serve(socket, test)

      _ ->
        :ok
    end
  end

  test "only an authenticated connection confirms sign-in" do
    assert :connected =
             ConnectionCheck.classify_success(%{smtp_tls_mode: "tls", smtp_auth_method: "none"})

    assert :signed_in =
             ConnectionCheck.classify_success(%{
               smtp_tls_mode: "starttls",
               smtp_auth_method: "password"
             })

    assert :unencrypted =
             ConnectionCheck.classify_success(%{smtp_tls_mode: "none", smtp_auth_method: "none"})
  end

  test "an unencrypted connection is checked without signing in", %{user: user, project: project} do
    fake_server()

    assert {:ok, :unencrypted} == ConnectionCheck.check(nil, project.id, form(%{}), user.id)
    refute_received {:smtp_line, "AUTH" <> _}
  end

  test "a closed port and a silent server are reported", %{user: user, project: project} do
    assert {:error, :unreachable} == ConnectionCheck.check(nil, project.id, form(%{}), user.id)

    fake_server(false)
    Application.put_env(:keila, ConnectionCheck, timeout: 300)
    on_exit(fn -> Application.delete_env(:keila, ConnectionCheck) end)

    assert {:error, :timeout} == ConnectionCheck.check(nil, project.id, form(%{}), user.id)
  end

  test "only the allowed ports are checked", %{user: user, project: project} do
    assert {:error, :port} ==
             ConnectionCheck.check(nil, project.id, form(%{"smtp_port" => "5432"}), user.id)
  end

  test "the saved password only goes to the saved server", %{user: user, project: project} do
    sender =
      insert!(:mailings_sender,
        project_id: project.id,
        config: %{
          type: "smtp",
          smtp_relay: "127.0.0.1",
          smtp_port: @port,
          smtp_tls_mode: "starttls",
          smtp_auth_method: "password",
          smtp_username: "club",
          smtp_password: "saved"
        }
      )

    without_password = fn config ->
      form(Map.merge(%{"smtp_tls_mode" => "starttls", "smtp_password" => ""}, config))
    end

    for change <- [
          %{"smtp_relay" => "mail.example.org"},
          %{"smtp_port" => "587"},
          %{"smtp_username" => "other"},
          %{"smtp_tls_mode" => "tls"}
        ] do
      assert {:error, :password_required} ==
               ConnectionCheck.check(sender, project.id, without_password.(change), user.id)
    end

    # Unchanged values use the saved password; nothing listens on the port.
    assert {:error, :unreachable} ==
             ConnectionCheck.check(sender, project.id, without_password.(%{}), user.id)

    # A new sender has no saved password.
    assert {:error, :password_required} ==
             ConnectionCheck.check(nil, project.id, without_password.(%{}), user.id)
  end

  test "other sender types are not checked", %{user: user, project: project} do
    assert {:error, :not_smtp} ==
             ConnectionCheck.check(nil, project.id, form(%{"type" => "ses"}), user.id)
  end

  test "ten checks per user in 15 minutes", %{user: user, project: project} do
    params = form(%{"smtp_port" => "5432"})

    for _ <- 1..10 do
      assert {:error, :port} == ConnectionCheck.check(nil, project.id, params, user.id)
    end

    assert {:error, :rate_limited} == ConnectionCheck.check(nil, project.id, params, user.id)
  end

  test "server errors become categories" do
    assert :auth == ConnectionCheck.classify({:permanent_failure, ~c"host", :auth_failed})
    assert :no_auth == ConnectionCheck.classify({:missing_requirement, ~c"host", :auth})
    assert :tls == ConnectionCheck.classify({:missing_requirement, ~c"host", :tls})
    assert :tls == ConnectionCheck.classify({:temporary_failure, ~c"host", :tls_failed})
    assert :timeout == ConnectionCheck.classify({:network_failure, ~c"host", {:error, :timeout}})

    assert :unreachable ==
             ConnectionCheck.classify({:network_failure, ~c"host", {:error, :econnrefused}})

    assert :failed == ConnectionCheck.classify({:unexpected_response, ~c"host", ["500 no"]})
  end
end
