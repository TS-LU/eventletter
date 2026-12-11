defmodule Keila.TwoFactor.Release do
  @moduledoc """
  Operator command to remove the second factor of one account (ADR 0013),
  for a user who lost both the phone and the recovery codes.

  In the Docker image:

      docker compose exec app /opt/app/bin/keila rpc \\
        'Keila.TwoFactor.Release.reset("member@example.org")'

  The user gets the email that two-factor sign-in was turned off. There is
  deliberately no reset in the web interface.
  """

  import Ecto.Query
  alias Keila.{Auth, Repo, TwoFactor}

  @spec reset(String.t()) :: :ok | {:error, :user_not_found | :not_enabled}
  def reset(email) when is_binary(email) do
    with %Auth.User{} = user <- find_user(email) || {:error, :user_not_found},
         true <-
           TwoFactor.enabled?(user.id) || TwoFactor.pending_secret(user.id) != nil ||
             {:error, :not_enabled} do
      :ok = TwoFactor.disable(user.id)
      if TwoFactor.mode() != :off, do: TwoFactor.NoticeWorker.enqueue(user.id, :disabled)
      IO.puts("Two-factor sign-in removed for #{user.email}.")
      :ok
    else
      {:error, :user_not_found} = error ->
        IO.puts("No user with this email address.")
        error

      {:error, :not_enabled} = error ->
        IO.puts("This user has no second factor.")
        error
    end
  end

  # Case-insensitive, like the address people type.
  defp find_user(email) do
    email = email |> String.trim() |> String.downcase()
    Repo.one(from(u in Auth.User, where: fragment("lower(?)", u.email) == ^email, limit: 1))
  end
end
