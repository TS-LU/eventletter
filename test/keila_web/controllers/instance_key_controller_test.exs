defmodule KeilaWeb.InstanceKeyControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  alias Keila.InstanceKeys

  setup %{conn: conn} do
    {root, user} = with_seed()
    {admin_conn, _} = with_login_and_project(conn, user: root)
    {user_conn, _} = with_login_and_project(conn, user: user)
    %{admin_conn: admin_conn, user_conn: user_conn, root: root}
  end

  test "an administrator creates a key, sees it once and revokes it", %{
    admin_conn: conn,
    root: root
  } do
    params = %{
      "name" => "Monitoring",
      "rights" => ["status"],
      "days" => "30",
      "allowed_cidrs" => "192.0.2.0/24"
    }

    created =
      post(conn, Routes.instance_key_path(conn, :create), %{
        "instance_key" => params,
        "step_up" => %{"current_password" => "BatteryHorseStaple"}
      })

    body = html_response(created, 200)
    [token] = InstanceKeys.list()
    assert Plug.Conn.get_resp_header(created, "cache-control") == ["no-store"]

    assert token.user_id == root.id
    assert body =~ ~r/value="eli_[A-Za-z0-9_-]{43}"/

    body = html_response(get(conn, Routes.instance_key_path(conn, :index)), 200)
    assert body =~ token.data["hint"]
    refute body =~ ~r/eli_[A-Za-z0-9_-]{43}/

    delete(conn, Routes.instance_key_path(conn, :delete, token.id))
    assert InstanceKeys.list() == []
  end

  test "correcting the name preserves the restrictions", %{admin_conn: conn} do
    params = %{
      "name" => " x ",
      "rights" => ["metrics"],
      "days" => "30",
      "allowed_cidrs" => "192.0.2.0/24"
    }

    page =
      conn
      |> post("/admin/instance-keys", %{
        "instance_key" => params,
        "step_up" => %{"current_password" => "BatteryHorseStaple"}
      })
      |> html_response(400)
      |> Floki.parse_document!()

    assert Floki.find(page, ~s(input[value="192.0.2.0/24"])) != []
    assert Floki.find(page, ~s(option[value="30"][selected])) != []
    assert Floki.find(page, ~s(input[value="metrics"][checked])) != []
    assert InstanceKeys.list() == []
  end

  test "a wrong range creates nothing", %{admin_conn: conn} do
    params = %{
      "name" => "Monitoring",
      "rights" => ["status"],
      "days" => "30",
      "allowed_cidrs" => "nowhere"
    }

    conn =
      post(conn, Routes.instance_key_path(conn, :create), %{
        "instance_key" => params,
        "step_up" => %{"current_password" => "BatteryHorseStaple"}
      })

    assert html_response(conn, 400) =~ "An address range is not valid"
    assert InstanceKeys.list() == []
  end

  test "a normal user gets not found", %{user_conn: conn} do
    assert_error_sent 404, fn -> get(conn, Routes.instance_key_path(conn, :index)) end

    assert_error_sent 404, fn ->
      post(conn, Routes.instance_key_path(conn, :create), %{
        "instance_key" => %{},
        "step_up" => %{"current_password" => "BatteryHorseStaple"}
      })
    end

    assert InstanceKeys.list() == []
  end
end
