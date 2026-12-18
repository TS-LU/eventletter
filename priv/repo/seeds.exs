# Script for populating the database. You can run it as:
#
#     mix run priv/repo/seeds.exs
#

require Logger
alias Keila.{Repo, Auth}

default_email = "root@localhost"

if Repo.all(Auth.Group) == [] do
  # Eventletter: a production install needs a password before the first start
  if Application.get_env(:keila, :require_initial_password, false) and
       System.get_env("KEILA_PASSWORD") in [nil, ""] do
    raise "Set KEILA_PASSWORD before starting with an empty database"
  end

  email =
    case System.get_env("KEILA_USER") do
      email when email not in ["", nil] ->
        email

      _empty ->
        Logger.warning("KEILA_USER not set. Creating root user with email: #{default_email}")
        default_email
    end

  password =
    case System.get_env("KEILA_PASSWORD") do
      password when password not in ["", nil] ->
        password

      _empty ->
        password = :crypto.strong_rand_bytes(24) |> Base.url_encode64()
        Logger.warning("KEILA_PASSWORD not set. Setting random root user password: #{password}")
        password
    end

  {:ok, :ok} =
    Repo.transaction(fn ->
      group = Repo.insert!(%Auth.Group{name: "root"})
      role = Repo.insert!(%Auth.Role{name: "root"})
      permission = Repo.insert!(%Auth.Permission{name: "administer_keila"})
      Repo.insert!(%Auth.RolePermission{role_id: role.id, permission_id: permission.id})

      with {:ok, user} <-
             Auth.create_user(%{email: email, password: password},
               url_fn: & &1,
               skip_activation_email: true
             ),
           {:ok, _} <- Auth.activate_user(user.id),
           :ok <- Auth.add_user_group_role(user.id, group.id, role.id) do
        :ok
      else
        {:error, %Ecto.Changeset{errors: errors}} ->
          raise "Initial setup failed for fields #{inspect(Keyword.keys(errors))}"

        _ ->
          raise "Initial setup failed"
      end
    end)

  Logger.info("Created root user with #{email}")
else
  Logger.info("Database already populated, not populating database.")
end
