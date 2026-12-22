defmodule KeilaWeb.EventLogPrivacyTest do
  @moduledoc """
  The log of the instance has no personal link of an event: whoever has one can
  answer for the person.
  """
  # Changes the log level of the whole instance
  use KeilaWeb.ConnCase, async: false
  import ExUnit.CaptureLog
  import Keila.EventsTestHelper

  alias Keila.Events

  setup do
    level = Logger.level()
    on_exit(fn -> Logger.configure(level: level) end)

    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    {event, [p]} = published_event!(project)
    %{event: event, participant: p}
  end

  test "has no reply, withdraw or confirmation link", %{conn: conn, event: event, participant: p} do
    reply = URI.parse(Events.reply_url(p)).path
    withdraw = URI.parse(Events.withdraw_url(p)).path
    token = "not-a-real-confirmation-token"

    log =
      capture_log(fn ->
        Logger.configure(level: :debug)

        assert redirected_to(get(conn, reply)) == "/e/r/#{event.id}"
        get(build_conn(), withdraw)
        get(build_conn(), "/e/confirm/#{token}")
        get(build_conn(), "/e/r/#{event.id}")
        Logger.configure(level: :warning)
      end)

    # The capture works: other pages are logged
    assert log =~ "GET /e/r/#{event.id}"

    refute log =~ List.last(String.split(reply, "/"))
    refute log =~ List.last(String.split(withdraw, "/"))
    refute log =~ token
  end
end
