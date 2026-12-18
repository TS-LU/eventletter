defmodule Keila.InstanceUpdatesTest do
  use Keila.DataCase, async: false

  alias Keila.Instance

  @newer "999.0.0"

  setup do
    previous = Application.fetch_env(:keila, :update_checks_enabled)
    Application.put_env(:keila, :update_checks_enabled, true)

    on_exit(fn ->
      Application.delete_env(:keila, :update_check_request_options)

      case previous do
        {:ok, value} -> Application.put_env(:keila, :update_checks_enabled, value)
        :error -> Application.delete_env(:keila, :update_checks_enabled)
      end
    end)
  end

  defp answer(releases) do
    test_pid = self()

    plug = fn conn ->
      send(test_pid, {:asked, conn.host, conn.request_path})

      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(200, Jason.encode!(releases))
    end

    Application.put_env(:keila, :update_check_request_options, plug: plug)
  end

  defp release(tag, extra \\ %{}),
    do: Map.merge(%{"tag_name" => tag, "published_at" => "2026-12-01T10:00:00Z"}, extra)

  test "asks for the releases of EventLetter and keeps the newer ones" do
    answer([
      release("v" <> @newer),
      release("v998.0.0", %{"prerelease" => true}),
      release("v997.0.0", %{"draft" => true}),
      release("v0.0.1"),
      release("nightly")
    ])

    assert [%{version: @newer}] = Instance.fetch_updates()
    assert_received {:asked, "api.github.com", "/repos/TS-LU/eventletter/releases"}
  end

  test "the worker stores what it found" do
    answer([release("v" <> @newer)])

    refute Instance.updates_available?()
    Instance.UpdateCronWorker.perform(%Oban.Job{})

    assert Instance.updates_available?()
    assert [%{version: @newer}] = Instance.get_available_updates()
  end

  test "a failed check preserves the latest known releases" do
    answer([release("v" <> @newer)])
    Instance.UpdateCronWorker.perform(%Oban.Job{})

    unavailable = fn conn -> Plug.Conn.send_resp(conn, 503, "") end
    Application.put_env(:keila, :update_check_request_options, plug: unavailable)
    Instance.UpdateCronWorker.perform(%Oban.Job{})
    assert [%{version: @newer}] = Instance.get_available_updates()

    answer([])
    Instance.UpdateCronWorker.perform(%Oban.Job{})
    assert Instance.get_available_updates() == []
  end

  test "an invalid publication date keeps the last successful list" do
    answer([release("v" <> @newer)])
    Instance.UpdateCronWorker.perform(%Oban.Job{})

    answer([release("v" <> @newer, %{"published_at" => nil})])
    assert {:cancel, :update_check_unavailable} = Instance.UpdateCronWorker.perform(%Oban.Job{})
    assert [%{version: @newer}] = Instance.get_available_updates()
  end

  test "asks nobody when turned off" do
    answer([release("v" <> @newer)])
    Application.put_env(:keila, :update_checks_enabled, false)

    Instance.UpdateCronWorker.perform(%Oban.Job{})

    refute_received {:asked, _, _}
    assert Instance.get_available_updates() == []
  end
end
