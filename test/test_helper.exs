# Eventletter: tests that run at the same time must not wait for each other's
# rows (see Keila.SandboxIndexes).
Keila.SandboxIndexes.scope_to_transactions(Keila.Repo)
Ecto.Adapters.SQL.Sandbox.mode(Keila.Repo, :manual)

# Eventletter: load all modules before the first test. Otherwise a module is
# loaded on its first call through the code server, and on a busy CI runner
# tests timed out after 60 s while they waited for it.
Application.load(:floki)

for {app, _description, _version} <- Application.loaded_applications() do
  app |> Application.spec(:modules) |> List.wrap() |> Code.ensure_all_loaded()
end

ExUnit.configure(exclude: :skip)
ExUnit.start()
