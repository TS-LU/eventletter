defmodule Keila.Mailings.SharedSESTest do
  use KeilaWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest

  alias Keila.Mailings.SenderAdapters.Shared.SES

  @access_key "fake-access-key-for-tests"
  @secret "fake-secret-for-tests"

  defmodule HttpClient do
    @behaviour ExAws.Request.HttpClient

    @impl true
    def request(method, url, body, headers, _opts) do
      %{pid: pid, status: status} = Application.fetch_env!(:keila, __MODULE__)
      send(pid, {:aws_request, method, to_string(url), to_string(body), Map.new(headers)})

      {:ok, %{status_code: status, headers: [], body: response(status)}}
    end

    defp response(200), do: "<Response></Response>"

    defp response(_status) do
      """
      <ErrorResponse><Error><Type>Sender</Type><Code>InvalidClientTokenId</Code>
      <Message>The security token included in the request is invalid.</Message></Error>
      <RequestId>1</RequestId></ErrorResponse>
      """
    end
  end

  setup do
    previous = Application.fetch_env(:ex_aws, :http_client)
    Application.put_env(:ex_aws, :http_client, HttpClient)
    respond_with(200)

    on_exit(fn ->
      Application.delete_env(:keila, HttpClient)

      case previous do
        {:ok, client} -> Application.put_env(:ex_aws, :http_client, client)
        :error -> Application.delete_env(:ex_aws, :http_client)
      end
    end)

    shared_sender =
      insert!(:mailings_shared_sender,
        config: %{
          type: "ses",
          ses_region: "eu-west-1",
          ses_access_key: @access_key,
          ses_secret: @secret
        }
      )

    %{shared_sender: shared_sender}
  end

  @tag :mailings_ses
  test "the verification email is requested with the credentials of the shared sender",
       %{shared_sender: shared_sender} do
    sender = insert_sender(insert!(:project, group: insert!(:group)), shared_sender)
    assert {:ok, _sender} = SES.deliver_verification_email(sender, token_params(sender), nil)

    assert "DeleteCustomVerificationEmailTemplate" == signed_action()
    assert "CreateCustomVerificationEmailTemplate" == signed_action()
    assert "SendCustomVerificationEmail" == signed_action()
    refute_received {:aws_request, _, _, _, _}
  end

  @tag :mailings_ses
  test "the template is removed with the credentials of the shared sender", %{
    shared_sender: shared_sender
  } do
    sender = insert_sender(insert!(:project, group: insert!(:group)), shared_sender)
    assert :ok = SES.after_from_email_verification(sender)

    assert "DeleteCustomVerificationEmailTemplate" == signed_action()
    refute_received {:aws_request, _, _, _, _}
  end

  @tag :mailings_ses
  test "a refused request shows the credentials neither in the log nor in the error",
       %{shared_sender: shared_sender} do
    sender = insert_sender(insert!(:project, group: insert!(:group)), shared_sender)
    respond_with(403)

    log =
      capture_log(fn ->
        {kind, reason, stacktrace} =
          try do
            SES.deliver_verification_email(sender, token_params(sender), nil)
            flunk("the refused request must raise")
          rescue
            error in ExAws.Error -> {:error, error, __STACKTRACE__}
          end

        message = Exception.format(kind, reason, stacktrace)
        assert message =~ "InvalidClientTokenId"
        refute message =~ @access_key
        refute message =~ @secret
      end)

    refute log =~ @access_key
    refute log =~ @secret
  end

  @tag :mailings_ses
  test "a refused request on the sender page shows the credentials in no log level",
       %{conn: conn, shared_sender: shared_sender} do
    allow_shared_ses()
    {conn, project} = with_login_and_project(conn)

    sender = insert_sender(project, shared_sender)

    {:ok, lv, _html} = live(conn, Routes.sender_path(conn, :edit, project.id, sender.id))
    respond_with(403)
    Process.flag(:trap_exit, true)

    log =
      capture_debug_log(fn ->
        catch_exit(render_click(lv, "send_verification_email"))
      end)

    assert log =~ "InvalidClientTokenId"
    assert log =~ "SenderEditLive"
    refute log =~ @access_key
    refute log =~ @secret
  end

  @tag :mailings_ses
  test "saving a shared sender shows the credentials in no log level" do
    log =
      capture_debug_log(fn ->
        assert {:ok, shared_sender} =
                 Keila.Mailings.create_shared_sender(%{
                   "name" => "Shared",
                   "config" => %{
                     "type" => "ses",
                     "ses_region" => "eu-west-1",
                     "ses_access_key" => @access_key,
                     "ses_secret" => @secret
                   }
                 })

        refute inspect(shared_sender) =~ @secret
      end)

    assert log =~ "mailings_shared_senders"
    refute log =~ @access_key
    refute log =~ @secret
  end

  @tag :mailings_ses
  test "a changeset shows no credentials" do
    changeset =
      Keila.Mailings.Sender.Config.changeset(%{
        "type" => "ses",
        "ses_region" => "eu-west-1",
        "ses_access_key" => @access_key,
        "ses_secret" => @secret
      })

    assert changeset.valid?
    refute inspect(changeset) =~ @access_key
    refute inspect(changeset) =~ @secret
  end

  defp capture_debug_log(fun) do
    level = Logger.level()
    Logger.configure(level: :debug)

    try do
      capture_log([level: :debug], fun)
    after
      Logger.configure(level: level)
    end
  end

  # The test configuration has no shared adapters.
  defp allow_shared_ses do
    config = Application.fetch_env!(:keila, Keila.Mailings.SenderAdapters)

    Application.put_env(
      :keila,
      Keila.Mailings.SenderAdapters,
      Keyword.put(config, :shared_adapters, [SES])
    )

    on_exit(fn -> Application.put_env(:keila, Keila.Mailings.SenderAdapters, config) end)
  end

  defp respond_with(status) do
    Application.put_env(:keila, HttpClient, %{pid: self(), status: status})
  end

  defp insert_sender(project, shared_sender) do
    insert!(:mailings_sender,
      project_id: project.id,
      config: %{type: "shared_ses"},
      shared_sender: shared_sender
    )
  end

  defp token_params(sender) do
    %{
      scope: "mailings.verify_sender",
      user_id: nil,
      data: %{email: sender.from_email, sender_id: sender.id},
      expires_at: DateTime.utc_now(:second) |> DateTime.add(1, :hour)
    }
  end

  # Checks that the next request goes to SES, is signed with the key of the
  # shared sender and does not carry the secret; returns its action.
  defp signed_action do
    assert_received {:aws_request, :post, url, body, headers}
    assert URI.parse(url).host == "email.eu-west-1.amazonaws.com"
    assert headers["Authorization"] =~ "Credential=#{@access_key}/"
    refute inspect({url, body, headers}) =~ @secret

    URI.decode_query(body)["Action"]
  end
end
