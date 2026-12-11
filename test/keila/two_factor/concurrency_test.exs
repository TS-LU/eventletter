defmodule Keila.TwoFactor.ConcurrencyTest do
  # Runs with real database connections outside the test sandbox, so that
  # parallel requests really overlap. The data is removed afterwards.
  use ExUnit.Case, async: false
  import Ecto.Query
  alias Ecto.Adapters.SQL.Sandbox
  alias Keila.{Repo, TwoFactor}
  alias Keila.Auth.User
  alias Keila.TwoFactor.{RecoveryCode, SecondFactor, Vault}

  @parallel 6

  setup do
    user =
      unboxed(fn ->
        Repo.insert!(%User{
          email: "parallel-#{System.unique_integer([:positive])}@example.org",
          activated_at: DateTime.utc_now() |> DateTime.truncate(:second)
        })
      end)

    on_exit(fn ->
      unboxed(fn ->
        Repo.delete_all(
          from(j in "oban_jobs",
            where: fragment("?->>'user_id' = ?", j.args, ^to_string(user.id))
          )
        )

        Repo.delete_all(from(u in User, where: u.id == ^user.id))
      end)
    end)

    %{user: user}
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  defp in_parallel(fun) do
    1..@parallel
    |> Enum.map(fn _ -> Task.async(fn -> unboxed(fun) end) end)
    |> Task.await_many(30_000)
  end

  test "parallel renewals leave exactly one set of recovery codes", %{user: user} do
    unboxed(fn ->
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      Repo.insert!(%SecondFactor{
        user_id: user.id,
        encrypted_secret: Vault.encrypt(NimbleTOTP.secret()),
        confirmed_at: now
      })
    end)

    results = in_parallel(fn -> TwoFactor.regenerate_recovery_codes(user.id) end)
    assert Enum.all?(results, &match?({:ok, [_ | _]}, &1))

    unboxed(fn ->
      assert Repo.aggregate(from(c in RecoveryCode, where: c.user_id == ^user.id), :count) == 10
    end)
  end

  test "parallel first setups do not fail", %{user: user} do
    results = in_parallel(fn -> TwoFactor.start_setup(user.id) end)
    assert Enum.all?(results, &match?({:ok, %{id: _, secret: _}}, &1))

    unboxed(fn ->
      assert Repo.aggregate(from(f in SecondFactor, where: f.user_id == ^user.id), :count) == 1
    end)
  end
end
