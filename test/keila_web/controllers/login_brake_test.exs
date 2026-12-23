defmodule KeilaWeb.LoginBrakeTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo
  import Swoosh.TestAssertions

  setup do
    on_exit(fn -> Application.delete_env(:keila, KeilaWeb.LoginBrake) end)
    {_root, user} = with_seed()
    %{user: user}
  end

  defp login(email, password) do
    post(build_conn(), Routes.auth_path(build_conn(), :post_login),
      user: %{email: email, password: password}
    )
  end

  test "five wrong passwords lock the account, also for the right password", %{user: user} do
    for _ <- 1..4, do: assert(html_response(login(user.email, "wrong"), 400))

    conn = login(user.email, "wrong")
    assert html_response(conn, 429) =~ "Please try again in 5 minutes"

    conn = login(user.email, "BatteryHorseStaple")
    assert html_response(conn, 429) =~ "Sign-in is not possible"
    assert is_nil(get_session(conn, :token))

    assert_enqueued(
      worker: Keila.TwoFactor.NoticeWorker,
      args: %{"kind" => "sign_in_locked", "user_id" => user.id}
    )

    # Another lock within the hour sends no second email.
    Keila.Repo.update_all(Keila.LoginThrottle.Entry, set: [locked_until: nil])
    for _ <- 1..5, do: login(user.email, "wrong")

    assert length(
             all_enqueued(
               worker: Keila.TwoFactor.NoticeWorker,
               args: %{"kind" => "sign_in_locked"}
             )
           ) ==
             1
  end

  test "unknown addresses get the same answer and no email" do
    for _ <- 1..4, do: login("nobody@example.org", "wrong")
    conn = login("nobody@example.org", "wrong")
    assert html_response(conn, 429) =~ "Please try again in 5 minutes"
    refute_enqueued(worker: Keila.TwoFactor.NoticeWorker)
  end

  test "a successful sign-in resets the counter", %{user: user} do
    for _ <- 1..4, do: login(user.email, "wrong")
    assert redirected_to(login(user.email, "BatteryHorseStaple"), 302)
    for _ <- 1..4, do: login(user.email, "wrong")
    assert redirected_to(login(user.email, "BatteryHorseStaple"), 302)
  end

  test "the notice email names the time of the end of the lock", %{user: user} do
    until = ~U[2026-12-11 10:05:37Z]

    :ok =
      perform_job(Keila.TwoFactor.NoticeWorker, %{
        "user_id" => user.id,
        "kind" => "sign_in_locked",
        "locked_until" => DateTime.to_iso8601(until)
      })

    assert_email_sent(fn email ->
      assert email.text_body =~ "11:05:37 (+0100)"
      assert email.text_body =~ "set up two-factor sign-in"
      refute email.text_body =~ "203.0.113"
      true
    end)
  end

  test "the IP address counts only behind a trusted proxy" do
    conn =
      build_conn()
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> put_req_header("x-forwarded-for", "198.51.100.1, 203.0.113.9")

    assert KeilaWeb.LoginBrake.client_ip(conn) == "203.0.113.9"

    untrusted = %{conn | remote_ip: {172, 17, 0, 1}}
    assert KeilaWeb.LoginBrake.client_ip(untrusted) == nil

    Application.put_env(:keila, KeilaWeb.LoginBrake, trusted_proxies: ["172.17.0.1"])
    assert KeilaWeb.LoginBrake.client_ip(untrusted) == "203.0.113.9"

    garbage = put_req_header(conn, "x-forwarded-for", "not an ip")
    assert KeilaWeb.LoginBrake.client_ip(garbage) == nil
  end

  test "an IPv4 address counts alone, an IPv6 address with its /64 network" do
    network = &KeilaWeb.LoginBrake.network/1
    assert network.("203.0.113.9") == "203.0.113.9"
    assert network.("2001:db8:0:1:a:b:c:d") == network.("2001:db8:0:1::1")
    refute network.("2001:db8:0:2::1") == network.("2001:db8:0:1::1")
  end

  test "wrong passwords from one IPv6 network count together", %{user: user} do
    login_from = fn ip, email, password ->
      build_conn()
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> put_req_header("x-forwarded-for", ip)
      |> post(Routes.auth_path(build_conn(), :post_login),
        user: %{email: email, password: password}
      )
    end

    # Always another address of the network and another account
    for n <- 1..30,
        do: login_from.("2001:db8:0:1::#{n}", "nobody#{n}@example.org", "wrong")

    conn = login_from.("2001:db8:0:1:ffff::1", user.email, "BatteryHorseStaple")
    assert html_response(conn, 429) =~ "Sign-in is not possible"

    conn = login_from.("2001:db8:0:2::1", user.email, "BatteryHorseStaple")
    assert redirected_to(conn, 302)
  end

  test "the last header line counts, and IPv4 in IPv6 form is the same address" do
    conn = %{
      Phoenix.ConnTest.build_conn()
      | remote_ip: {0, 0, 0, 0, 0, 0xFFFF, 0x7F00, 1},
        req_headers: [
          {"x-forwarded-for", "198.51.100.1"},
          {"x-forwarded-for", "203.0.113.9"}
        ]
    }

    assert KeilaWeb.LoginBrake.client_ip(conn) == "203.0.113.9"
  end

  test "repeated password reset requests are slowed down without a hint", %{user: user} do
    reset = fn ->
      post(build_conn(), Routes.auth_path(build_conn(), :post_reset), %{
        "user" => %{"email" => user.email},
        "h-captcha-response" => "10000000-aaaa-bbbb-cccc-000000000001"
      })
    end

    for _ <- 1..5, do: assert(html_response(reset.(), 200))
    conn = reset.()
    assert html_response(conn, 200)

    sent =
      all_enqueued(
        worker: Keila.Auth.SystemMailerWorker,
        args: %{"email" => "password_reset_link"}
      )
      |> length()

    assert sent == 5
  end
end
