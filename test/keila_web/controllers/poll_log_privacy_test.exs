defmodule KeilaWeb.PollLogPrivacyTest do
  @moduledoc """
  The log of the instance must not say what a person answered in an anonymous
  poll, also not with `LOG_LEVEL=debug`.
  """
  # Changes the log level of the whole instance
  use KeilaWeb.ConnCase, async: false
  import ExUnit.CaptureLog

  alias Keila.Polls

  setup do
    level = Logger.level()
    on_exit(fn -> Logger.configure(level: level) end)

    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Summer party",
        "time_zone" => "Europe/Luxembourg",
        "anonymous" => true,
        "options" => [%{"starts_at" => ~U[2099-03-02 18:00:00Z]}]
      })

    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    [participant] = Polls.get_poll_participants(poll)
    %{poll: poll, participant: participant}
  end

  test "has neither the personal link nor the answers", %{conn: conn, poll: poll, participant: p} do
    [option] = poll.options
    hmac = Polls.answer_link_hmac(p.id, p.link_version)
    token = KeilaWeb.PublicLinks.form_token(p, Polls.shown_options(poll))
    ballot_key = Keila.PersonalLinks.hmac("poll-ballot", p.id, 0)

    log =
      capture_log(fn ->
        Logger.configure(level: :debug)

        conn = get(conn, "/p/#{p.id}/#{p.link_version}/#{hmac}")

        conn =
          post(recycle(conn), "/p/r/#{poll.id}", %{
            "form" => token,
            "answers" => %{to_string(option.id) => "maybe"}
          })

        assert html_response(conn, 200) =~ "Your answers have been saved."
        # A second time: the ballot is looked up and replaced
        get(recycle(conn), "/p/r/#{poll.id}")
        Logger.configure(level: :warning)
      end)

    # The capture works and has the database queries
    assert log =~ "QUERY OK"
    assert log =~ "POST /p/r/#{poll.id}"

    refute log =~ hmac
    refute log =~ ballot_key
    refute log =~ token
    # The column of the setting is no answer
    refute log =~ ~r/(?<!allow_)maybe/
    refute log =~ ~s(INSERT INTO "poll_votes")
    refute log =~ ~s(DELETE FROM "poll_votes")
  end
end
