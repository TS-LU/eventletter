defmodule KeilaWeb.PublicEventGlobalRateLimitTest do
  # Not async: changes the application environment and a shared bucket.
  use KeilaWeb.ConnCase, async: false

  import Keila.EventsTestHelper
  alias Keila.Events
  alias KeilaWeb.PublicEventController

  setup do
    previous = Application.get_env(:keila, PublicEventController)
    Application.put_env(:keila, PublicEventController, global_limit: 3)
    ExRated.delete_bucket(PublicEventController.global_rate_limit_bucket())

    on_exit(fn ->
      if previous,
        do: Application.put_env(:keila, PublicEventController, previous),
        else: Application.delete_env(:keila, PublicEventController)

      ExRated.delete_bucket(PublicEventController.global_rate_limit_bucket())
    end)

    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    {_event, participants} = published_event!(project, 4)
    %{participants: participants}
  end

  test "all link requests together count against the global limit", %{participants: ps} do
    [p1, p2, p3, p4] = ps

    for p <- [p1, p2, p3] do
      assert redirected_to(get(build_conn(), link_path(p)))
    end

    assert html_response(get(build_conn(), link_path(p4)), 429)
  end

  defp link_path(p) do
    "/e/#{p.id}/#{p.link_version}/#{Events.reply_link_hmac(p.id, p.link_version)}"
  end
end
