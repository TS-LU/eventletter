# Eventletter: tests that run at the same time must not wait for each other's
# rows (see Keila.SandboxIndexes).
Keila.SandboxIndexes.scope_to_transactions(Keila.Repo)
Ecto.Adapters.SQL.Sandbox.mode(Keila.Repo, :manual)
ExUnit.configure(exclude: :skip)
ExUnit.start()
