defmodule KeilaWeb.TwoFactorResetControllerTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo
  import ExUnit.CaptureLog
  import Ecto.Query
  alias Keila.{Auth, Repo, TwoFactor}

  setup do
    on_exit(fn -> Application.delete_env(:keila, Keila.TwoFactor) end)
    {root, user} = with_seed()
    %{root: root, user: user}
  end

  defp enable(user) do
    {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
    now = DateTime.utc_now() |> DateTime.add(-60, :second)

    {:ok, _codes} =
      TwoFactor.confirm_setup(
        user.id,
        setup_id,
        NimbleTOTP.verification_code(secret, time: now),
        now
      )

    secret
  end

  defp session_count(user_id) do
    Repo.aggregate(
      from(t in Auth.Token, where: t.user_id == ^user_id and t.scope == "web.session"),
      :count
    )
  end

  defp reset(conn, user, params) do
    post(conn, Routes.two_factor_reset_path(conn, :create, user.id), two_factor: params)
  end

  # Signs in first, then turns on the administrator's own second factor.
  defp admin_login(conn, root) do
    conn = with_login(conn, user: root)
    {recycle(conn), enable(root)}
  end

  defp valid(secret),
    do: %{password: "BatteryHorseStaple", code: NimbleTOTP.verification_code(secret)}

  test "an administrator resets another user with password and own code", %{
    conn: conn,
    root: root,
    user: user
  } do
    enable(user)
    {:ok, _} = Auth.create_token(%{scope: "web.session", user_id: user.id})
    assert session_count(user.id) > 0

    {conn, secret} = admin_login(conn, root)

    html = conn |> get(Routes.two_factor_reset_path(conn, :show, user.id)) |> html_response(200)
    assert html =~ user.email
    assert html =~ ~s|data-test="two-factor-reset"|

    previous_level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: previous_level) end)

    log =
      capture_log(fn ->
        conn = reset(recycle(conn), user, valid(secret))
        assert redirected_to(conn, 302) == Routes.user_admin_path(conn, :index)
      end)

    assert log =~ "reset by administrator"
    refute log =~ user.email
    refute TwoFactor.enabled?(user.id)
    assert TwoFactor.recovery_codes_left(user.id) == 0
    assert session_count(user.id) == 0
    assert_enqueued(worker: Keila.TwoFactor.NoticeWorker, args: %{"kind" => "reset"})
  end

  test "an administrator without own second factor is refused", %{
    conn: conn,
    root: root,
    user: user
  } do
    enable(user)
    conn = with_login(conn, user: root)

    html = conn |> get(Routes.two_factor_reset_path(conn, :show, user.id)) |> html_response(200)
    assert html =~ ~s|data-test="two-factor-reset-no-own-factor"|
    refute html =~ ~s|data-test="two-factor-reset"|

    conn = reset(recycle(conn), user, %{password: "BatteryHorseStaple"})
    assert html_response(conn, 403) =~ "Set up your own second factor first"
    assert TwoFactor.enabled?(user.id)
  end

  test "a wrong code or password changes nothing", %{conn: conn, root: root, user: user} do
    enable(user)
    {conn, secret} = admin_login(conn, root)

    conn = reset(conn, user, %{password: "BatteryHorseStaple", code: "000000"})
    assert html_response(conn, 400) =~ "not correct"

    conn = reset(recycle(conn), user, %{valid(secret) | password: "wrong"})
    assert html_response(conn, 400) =~ "password is not correct"

    assert TwoFactor.enabled?(user.id)
    refute_enqueued(worker: Keila.TwoFactor.NoticeWorker, args: %{"kind" => "reset"})
  end

  test "the own account cannot be reset here", %{conn: conn, root: root} do
    {conn, secret} = admin_login(conn, root)

    html = conn |> get(Routes.two_factor_reset_path(conn, :show, root.id)) |> html_response(200)
    refute html =~ ~s|data-test="two-factor-reset"|

    conn = reset(recycle(conn), root, valid(secret))
    assert html_response(conn, 403) =~ "your own second factor here"
    assert TwoFactor.enabled?(root.id)
  end

  test "a user without second factor is reported", %{conn: conn, root: root, user: user} do
    {conn, secret} = admin_login(conn, root)
    conn = reset(conn, user, valid(secret))
    assert html_response(conn, 400) =~ "no second factor"
  end

  test "attempts are limited per administrator", %{conn: conn, root: root, user: user} do
    enable(user)
    {conn, secret} = admin_login(conn, root)
    bucket = "two-factor-reset:" <> to_string(root.id)
    ExRated.delete_bucket(bucket)
    on_exit(fn -> ExRated.delete_bucket(bucket) end)

    for _ <- 1..10 do
      assert conn |> recycle() |> reset(user, %{password: "wrong"}) |> html_response(400)
    end

    conn = reset(recycle(conn), user, valid(secret))
    assert html_response(conn, 429) =~ "Too many attempts"
    assert TwoFactor.enabled?(user.id)
  end

  test "non-administrators and unknown users get a 404", %{conn: conn, root: root, user: user} do
    user_conn = with_login(conn, user: user)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(user_conn, Routes.two_factor_reset_path(user_conn, :show, root.id))
    end

    assert_raise KeilaWeb.NotFoundError, fn ->
      reset(recycle(user_conn), root, %{password: "BatteryHorseStaple"})
    end

    admin_conn = with_login(build_conn(), user: root)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(admin_conn, "/admin/users/nope/two-factor-reset")
    end
  end
end
