defmodule Keila.InstanceKeysTest do
  use Keila.DataCase, async: false

  import ExUnit.CaptureLog
  alias Keila.{Auth, InstanceKeys, Repo}
  alias Keila.Auth.Token
  alias Keila.InstanceKeys.{Cidr, Event}

  defp create(attrs \\ %{}),
    do: InstanceKeys.create(Map.merge(%{name: "Monitoring", rights: ["status"]}, attrs))

  defp expire(token) do
    Repo.get!(Token, token.id)
    |> Ecto.Changeset.change(expires_at: DateTime.utc_now(:second) |> DateTime.add(-60))
    |> Repo.update!()
  end

  test "a key has the prefix, is shown once and is stored as a hash" do
    {:ok, token} = create()

    assert "eli_" <> _ = token.key
    stored = Repo.get!(Token, token.id)
    assert stored.key == nil
    assert stored.data["hint"] == String.slice(token.key, 0, 8)
    refute inspect(stored) =~ String.slice(token.key, 8, 30)
    assert {:ok, found} = InstanceKeys.authenticate(token.key, "192.0.2.1")
    assert found.id == token.id
  end

  test "the lifetime is 30, 90 or 365 days" do
    {:ok, token} = create()
    assert DateTime.diff(token.expires_at, DateTime.utc_now(), :day) in 89..90

    assert {:error, :days} = create(%{days: nil})
    assert {:error, :days} = create(%{days: 9999})
  end

  test "name, rights and ranges are checked" do
    assert {:error, :name} = create(%{name: " a "})
    assert {:error, :rights} = create(%{rights: []})
    assert {:error, :rights} = create(%{rights: ["status", "contacts"]})
    assert {:error, :allowed_cidrs} = create(%{allowed_cidrs: ["192.0.2.0/33"]})
  end

  test "a key has only the chosen rights" do
    {:ok, token} = create(%{rights: ["metrics"]})

    assert InstanceKeys.right?(token, "metrics")
    refute InstanceKeys.right?(token, "status")
    refute InstanceKeys.right?(token, "sending")
  end

  test "an expired key is refused and noted once" do
    {:ok, token} = create()
    expire(token)

    assert {:error, :expired} = InstanceKeys.authenticate(token.key, "192.0.2.1")
    assert {:error, :expired} = InstanceKeys.authenticate(token.key, "192.0.2.1")
    assert Enum.count(InstanceKeys.events(), &(&1.action == "expired")) == 1
  end

  test "a revoked key is refused" do
    {:ok, token} = create()
    :ok = InstanceKeys.revoke(token.id)

    assert {:error, :invalid} = InstanceKeys.authenticate(token.key, "192.0.2.1")
    assert ["revoked", "created"] = Enum.map(InstanceKeys.events(), & &1.action)
  end

  test "project keys and instance keys do not replace each other" do
    {_root, user} = with_seed()
    {:ok, project_key} = Auth.create_api_key(user.id, 1, "script")
    {:ok, instance_key} = create()

    assert {:error, :invalid} = InstanceKeys.authenticate(project_key.key, "192.0.2.1")
    assert Auth.find_api_key(instance_key.key) == nil
    "eli_" <> random = instance_key.key
    assert Auth.find_api_key(random) == nil
  end

  test "a key from the web interface ends when the person is no administrator" do
    {root, user} = with_seed()
    {:ok, by_admin} = create(%{user_id: root.id})
    {:ok, by_user} = create(%{user_id: user.id})

    assert {:ok, _} = InstanceKeys.authenticate(by_admin.key, "192.0.2.1")
    assert {:error, :owner} = InstanceKeys.authenticate(by_user.key, "192.0.2.1")
  end

  test "removing the owner records the revocation of instance keys" do
    {root, _} = with_seed()
    {:ok, owned} = create(%{user_id: root.id})
    {:ok, other} = create()
    {:ok, number} = Token.Id.dump(owned.id)

    assert :ok = Keila.Admin.purge_user(root.id)
    refute Repo.get(Token, owned.id)
    assert Repo.get(Token, other.id)
    assert [%{token_id: ^number}] = Enum.filter(InstanceKeys.events(), &(&1.action == "revoked"))
  end

  test "password changes record revocation of the owner's instance keys" do
    {root, _} = with_seed()
    {:ok, owned} = create(%{user_id: root.id})
    {:ok, other} = create()
    {:ok, number} = Token.Id.dump(owned.id)

    assert {:ok, _} = Auth.update_user_password(root.id, %{password: Ecto.UUID.generate()})
    refute Repo.get(Token, owned.id)
    assert Repo.get(Token, other.id)
    assert [%{token_id: ^number}] = Enum.filter(InstanceKeys.events(), &(&1.action == "revoked"))
  end

  test "address ranges limit where a key works" do
    {:ok, token} = create(%{allowed_cidrs: ["192.0.2.0/24", "2001:db8::/32"]})

    assert {:ok, _} = InstanceKeys.authenticate(token.key, "192.0.2.200")
    assert {:ok, _} = InstanceKeys.authenticate(token.key, "2001:db8::7")
    assert {:error, :address} = InstanceKeys.authenticate(token.key, "198.51.100.1")
  end

  test "mapped IPv4 networks and addresses use matching prefix lengths" do
    for ip <- ["192.0.2.1", "::ffff:192.0.2.1"] do
      assert Cidr.member?(ip, ["::ffff:192.0.2.1"])
      assert Cidr.member?(ip, ["::ffff:192.0.2.0/120"])
    end

    refute Cidr.member?("192.0.3.1", ["::ffff:192.0.2.0/120"])
    refute Cidr.member?("192.0.2.1", ["::/0"])
  end

  test "ranges" do
    assert Cidr.member?("10.1.2.3", ["10.0.0.0/8"])
    assert Cidr.member?("::ffff:10.1.2.3", ["10.1.2.3"])
    assert Cidr.member?("198.51.100.1", ["0.0.0.0/0"])
    refute Cidr.member?("2001:db8::1", ["0.0.0.0/0"])
    refute Cidr.member?("unknown", ["0.0.0.0/0"])
    assert Cidr.parse("10.0.0.0/x") == :error
  end

  test "the time of last use is written at most once an hour" do
    {:ok, token} = create()
    {:ok, first} = InstanceKeys.authenticate(token.key, "192.0.2.1")
    {:ok, second} = InstanceKeys.authenticate(token.key, "192.0.2.1")

    assert first.data["last_used_at"]
    assert first.data["last_used_at"] == second.data["last_used_at"]
  end

  test "refused requests are one entry per hour, old entries are removed" do
    InstanceKeys.log_refused()
    InstanceKeys.log_refused()
    assert [%Event{action: "refused", count: 2, key_hint: nil}] = InstanceKeys.events()

    later = DateTime.utc_now(:second) |> DateTime.add(181, :day)
    InstanceKeys.purge_events(later)
    assert InstanceKeys.events() == []
  end

  test "the key is never written to the log" do
    Logger.configure(level: :debug)
    on_exit(fn -> Logger.configure(level: :warning) end)

    log =
      capture_log([level: :debug], fn ->
        {:ok, token} = create()
        InstanceKeys.authenticate(token.key, "192.0.2.1")
        send(self(), {:key, token.key})
      end)

    assert_received {:key, "eli_" <> random}
    refute log =~ random
  end

  test "the release task prints only the key" do
    output =
      ExUnit.CaptureIO.capture_io(fn ->
        Keila.ReleaseTasks.create_instance_key("Backup", ["status"], 30)
      end)

    assert "eli_" <> _ = key = String.trim(output)
    assert output == key <> "\n"
    assert [%{user_id: nil}] = InstanceKeys.list()
    assert {:ok, _} = InstanceKeys.authenticate(key, "192.0.2.1")
  end
end
