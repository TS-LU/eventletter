defmodule Keila.SandboxIndexesTest do
  use Keila.DataCase, async: true
  alias Keila.Auth.{Group, Permission}

  test "another test with the same rows does not have to wait" do
    insert!(:group)
    Keila.Repo.insert!(%Permission{name: "administer_keila"})
    test = self()

    other =
      Task.async(fn ->
        :ok = Ecto.Adapters.SQL.Sandbox.checkout(Keila.Repo)
        send(test, :started)
        Keila.Repo.insert!(%Group{name: "root"})
        Keila.Repo.insert!(%Permission{name: "administer_keila"})
        :inserted
      end)

    # Getting a connection takes longer than 100 ms on a busy CI runner
    assert_receive :started, 5_000
    assert Task.await(other, 5_000) == :inserted
  end

  test "a duplicate inside one test is still rejected" do
    insert!(:group)

    assert_raise Ecto.ConstraintError, ~r/root_group/, fn ->
      Keila.Repo.insert!(%Group{name: "second root"})
    end
  end
end
