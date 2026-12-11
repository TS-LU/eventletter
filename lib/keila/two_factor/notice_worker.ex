defmodule Keila.TwoFactor.NoticeWorker do
  @moduledoc """
  Sends a short email to a user when the second factor was turned on or off,
  a recovery code was used to sign in, or the code step was locked after too
  many wrong codes (ADR 0013), so an unexpected change is noticed.
  """
  use Oban.Worker, queue: :system_mailer, max_attempts: 5
  use Gettext, backend: KeilaWeb.Gettext.Backend
  import Swoosh.Email, except: [new: 0, new: 1]

  @kinds ~w(enabled disabled recovery_code_used locked)

  @doc """
  Queues the notice `kind` for the user.
  """
  @spec enqueue(Keila.Auth.User.id(), :enabled | :disabled | :recovery_code_used | :locked) ::
          {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(user_id, kind) do
    %{"user_id" => user_id, "kind" => Atom.to_string(kind)}
    |> new()
    |> Oban.insert()
  end

  @impl true
  def perform(%Oban.Job{args: %{"user_id" => user_id, "kind" => kind}}) when kind in @kinds do
    case Keila.Auth.get_user(user_id) do
      nil ->
        {:cancel, :user_not_found}

      user ->
        Gettext.put_locale(user.locale || "en")

        user
        |> build(String.to_existing_atom(kind))
        |> from({"Eventletter", from_email()})
        |> Keila.Mailer.deliver!(config())

        :ok
    end
  end

  @doc false
  def build(user, :enabled) do
    Swoosh.Email.new()
    |> to(user.email)
    |> subject(dgettext("two_factor", "Two-factor sign-in turned on"))
    |> text_body(
      dgettext(
        "two_factor",
        """
        Hello,

        two-factor sign-in has just been turned on for your account %{email}. From now on you need a code from your authenticator app or a recovery code when you sign in.

        If you did not do this, change your password right away and contact the administrator of your instance.
        """,
        email: user.email
      )
    )
  end

  def build(user, :disabled) do
    Swoosh.Email.new()
    |> to(user.email)
    |> subject(dgettext("two_factor", "Two-factor sign-in turned off"))
    |> text_body(
      dgettext(
        "two_factor",
        """
        Hello,

        two-factor sign-in has just been turned off for your account %{email}. You now sign in with your password only.

        If you did not do this, change your password right away, turn two-factor sign-in on again and contact the administrator of your instance.
        """,
        email: user.email
      )
    )
  end

  def build(user, :recovery_code_used) do
    Swoosh.Email.new()
    |> to(user.email)
    |> subject(dgettext("two_factor", "Recovery code used to sign in"))
    |> text_body(
      dgettext(
        "two_factor",
        """
        Hello,

        a recovery code was just used to sign in to your account %{email}. Each recovery code works only once. You can create new codes in your account settings.

        If you did not do this, change your password right away and contact the administrator of your instance.
        """,
        email: user.email
      )
    )
  end

  def build(user, :locked) do
    Swoosh.Email.new()
    |> to(user.email)
    |> subject(dgettext("two_factor", "Sign-in locked after wrong codes"))
    |> text_body(
      dgettext(
        "two_factor",
        """
        Hello,

        someone entered the correct password for your account %{email} but then several wrong codes. The code step is locked for %{minutes} minutes.

        If this was not you, your password is known to someone else. Change it right away and contact the administrator of your instance.
        """,
        email: user.email,
        minutes: Keila.TwoFactor.lock_minutes()
      )
    )
  end

  defp config(), do: Application.get_env(:keila, Keila.Auth.Emails, [])
  defp from_email(), do: config() |> Keyword.fetch!(:from_email)
end
