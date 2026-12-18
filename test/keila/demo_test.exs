defmodule Keila.DemoTest do
  use ExUnit.Case, async: false

  alias Keila.Demo

  setup do
    saved =
      for k <- ~w(DEMO_MODE DEMO_RESET_HOURS DEMO_LOGIN_EMAIL DEMO_LOGIN_PASSWORD),
          do: {k, System.get_env(k)}

    on_exit(fn ->
      for {k, v} <- saved, do: if(v, do: System.put_env(k, v), else: System.delete_env(k))
    end)

    for {k, _} <- saved, do: System.delete_env(k)
    :ok
  end

  test "the demo is off unless DEMO_MODE is true or 1" do
    refute Demo.enabled?()
    System.put_env("DEMO_MODE", "yes")
    refute Demo.enabled?()
    System.put_env("DEMO_MODE", "true")
    assert Demo.enabled?()
    System.put_env("DEMO_MODE", "1")
    assert Demo.enabled?()
  end

  test "the next reset is at the next multiple of the interval in UTC" do
    assert Demo.next_reset(~U[2026-12-12 00:00:00Z]) == ~U[2026-12-12 03:00:00Z]
    assert Demo.next_reset(~U[2026-12-12 02:59:59Z]) == ~U[2026-12-12 03:00:00Z]
    assert Demo.next_reset(~U[2026-12-12 10:30:00Z]) == ~U[2026-12-12 12:00:00Z]
    assert Demo.next_reset(~U[2026-12-12 22:00:00Z]) == ~U[2026-12-13 00:00:00Z]
    System.put_env("DEMO_RESET_HOURS", "6")
    assert Demo.next_reset(~U[2026-12-12 05:00:00Z]) == ~U[2026-12-12 06:00:00Z]
    System.put_env("DEMO_RESET_HOURS", "nonsense")
    assert Demo.reset_hours() == 3
  end

  test "the demo login needs both values" do
    assert Demo.login() == nil
    System.put_env("DEMO_LOGIN_EMAIL", "demo@example.org")
    assert Demo.login() == nil
    System.put_env("DEMO_LOGIN_PASSWORD", "secret words")
    assert Demo.login() == {"demo@example.org", "secret words"}
  end

  test "uploads are limited to one byte in the demo" do
    assert Demo.max_upload_size(8_000_000) == 8_000_000
    System.put_env("DEMO_MODE", "true")
    assert Demo.max_upload_size(8_000_000) == 1
  end

  test "an encoded path is checked in its decoded form" do
    assert Demo.locked?("GET", ["projects", "p1", "api%5Fkeys"])
    assert Demo.locked?("PUT", ["%61ccount"])
  end

  test "an email is discarded with an id" do
    assert {:ok, %{id: "demo-" <> _}} = Demo.discard(Swoosh.Email.new(to: "a@example.org"))
  end

  describe "locked?/2" do
    test "pages that are locked for every method" do
      for path <- [
            "/admin/users",
            "/admin/instance",
            "/projects/new",
            "/projects/p1/delete",
            "/projects/p1/senders/new",
            "/projects/p1/senders/s1/edit",
            "/projects/p1/api_keys",
            "/projects/p1/api_keys/new",
            "/projects/p1/contacts/import",
            "/projects/p1/contacts/export",
            "/projects/p1/export.zip",
            "/projects/p1/segments/s1/contacts_export",
            "/projects/p1/events/e1/export",
            "/projects/p1/polls/q1/export"
          ] do
        assert Demo.locked?("GET", String.split(path, "/", trim: true)), path
      end
    end

    test "pages that are only locked for changes" do
      for path <- [
            "/account",
            "/account/two-factor/disable",
            "/projects/p1/edit",
            "/projects/p1/theme",
            "/projects/p1/senders/s1",
            "/projects/p1/events/e1/attachments",
            "/projects/p1/event-templates/t1/files"
          ] do
        segments = String.split(path, "/", trim: true)
        assert Demo.locked?("PUT", segments), path
        assert Demo.locked?("POST", segments), path
        assert Demo.locked?("DELETE", segments), path
      end

      for path <- ["/account", "/projects/p1/edit", "/projects/p1/theme", "/projects/p1/senders"] do
        refute Demo.locked?("GET", String.split(path, "/", trim: true)), path
      end
    end

    test "everything that sends is locked for changes, previews stay open" do
      for path <- [
            "/projects/p1/events/e1/send",
            "/projects/p1/events/e1/updates",
            "/projects/p1/events/e1/remind",
            "/projects/p1/events/e1/messages/m1/send",
            "/projects/p1/events/e1/messages/m1/test",
            "/projects/p1/events/e1/email-preview/test",
            "/projects/p1/polls/q1/send",
            "/projects/p1/polls/q1/remind",
            "/projects/p1/polls/q1/preview/test",
            "/projects/p1/campaigns/c1/resend"
          ] do
        assert Demo.locked?("POST", String.split(path, "/", trim: true)), path
      end

      refute Demo.locked?("POST", ~w(projects p1 events e1 invite preview))
      refute Demo.locked?("POST", ~w(projects p1 campaigns c1 resend preview))
      refute Demo.locked?("GET", ~w(projects p1 events e1 send))
    end

    test "the normal work stays open" do
      for {method, path} <- [
            {"GET", "/projects/p1/campaigns"},
            {"POST", "/projects/p1/campaigns"},
            {"PUT", "/projects/p1/campaigns/c1"},
            {"POST", "/projects/p1/events"},
            {"GET", "/projects/p1/events/e1/attachments/f1"},
            {"GET", "/projects/p1/settings/general"},
            {"PUT", "/projects/p1/settings/texts"},
            {"GET", "/projects/p1/contacts"},
            {"POST", "/auth/login"}
          ] do
        refute Demo.locked?(method, String.split(path, "/", trim: true)), "#{method} #{path}"
      end
    end
  end
end
