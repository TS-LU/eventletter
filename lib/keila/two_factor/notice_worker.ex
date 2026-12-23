defmodule Keila.TwoFactor.NoticeWorker do
  @moduledoc """
  Sends a short email to a user when the second factor was turned on or off,
  a recovery code was used to sign in, or the code step was locked after too
  many wrong codes (ADR 0013), or a passkey was added or removed (ADR 0014),
  so an unexpected change is noticed.
  """
  use Oban.Worker, queue: :system_mailer, max_attempts: 5
  use Gettext, backend: KeilaWeb.Gettext.Backend
  import Swoosh.Email, except: [new: 0, new: 1]
  require Logger

  @kinds ~w(enabled disabled reset recovery_code_used locked password_changed sign_in_locked passkey_added passkey_removed)

  @doc """
  Queues the notice `kind` for the user. A failure is logged, so a missing
  notice can be traced; the change of the second factor itself is not
  undone. Callers that change the second factor in a transaction call this
  inside it, so the job is stored together with the change.
  """
  @spec enqueue(
          Keila.Auth.User.id(),
          :enabled
          | :disabled
          | :reset
          | :recovery_code_used
          | :locked
          | :password_changed
          | :sign_in_locked
          | :passkey_added
          | :passkey_removed,
          map()
        ) ::
          {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(user_id, kind, extra \\ %{}) do
    extra
    |> Map.merge(%{"user_id" => user_id, "kind" => Atom.to_string(kind)})
    |> new()
    |> Oban.insert()
    |> log_result(user_id, kind)
  end

  @doc false
  def log_result({:ok, _job} = result, _user_id, _kind), do: result

  def log_result(error, user_id, kind) do
    Logger.error(
      "Two-factor notice #{kind} for user #{user_id} could not be queued: #{inspect(error)}"
    )

    error
  end

  @impl true
  def perform(%Oban.Job{args: %{"user_id" => user_id, "kind" => kind} = args})
      when kind in @kinds do
    case Keila.Auth.get_user(user_id) do
      nil ->
        {:cancel, :user_not_found}

      user ->
        Gettext.put_locale(user.locale || "en")

        user
        |> build(String.to_existing_atom(kind), args)
        |> from({"EventLetter", from_email()})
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

        two-factor sign-in has just been turned off for your account %{email}.

        If you did not do this, change your password right away, turn two-factor sign-in on again and contact the administrator of your instance.
        """,
        email: user.email
      )
    )
  end

  def build(user, :reset) do
    Swoosh.Email.new()
    |> to(user.email)
    |> subject(dgettext("two_factor", "Two-factor sign-in removed by the administrator"))
    |> text_body(
      dgettext(
        "two_factor",
        """
        Hello,

        the administrator of your instance has just removed two-factor sign-in for your account %{email}. Your authenticator entry and recovery codes no longer work, and all your sessions were ended. Sign in with your password and set up two-factor sign-in again in your account settings.

        If you did not ask for this, change your password right away and contact the administrator of your instance.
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

  def build(user, :password_changed) do
    Swoosh.Email.new()
    |> to(user.email)
    |> subject(dgettext("two_factor", "Password changed"))
    |> text_body(
      dgettext(
        "two_factor",
        """
        Hello,

        the password of your account %{email} was just changed in the account settings. Other sessions of your account were ended.

        If you did not do this, reset your password right away with "Forgot password" on the sign-in page and contact the administrator of your instance.
        """,
        email: user.email
      )
    )
  end

  def build(user, :passkey_added) do
    Swoosh.Email.new()
    |> to(user.email)
    |> subject(dgettext("passkeys", "Passkey added"))
    |> text_body(
      dgettext(
        "passkeys",
        """
        Hello,

        a passkey was just added to your account %{email}. You can now confirm your sign-in with it. If your device allows it, the passkey also signs in without your password.

        If you did not do this, remove the passkey in your account settings, change your password right away and contact the administrator of your instance.
        """,
        email: user.email
      )
    )
  end

  def build(user, :passkey_removed) do
    Swoosh.Email.new()
    |> to(user.email)
    |> subject(dgettext("passkeys", "Passkey removed"))
    |> text_body(
      dgettext(
        "passkeys",
        """
        Hello,

        a passkey was just removed from your account %{email}.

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

  def build(user, :sign_in_locked, %{"locked_until" => until}) do
    {:ok, until, _} = DateTime.from_iso8601(until)

    local =
      case DateTime.shift_zone(until, "Europe/Luxembourg") do
        {:ok, datetime} -> datetime
        _ -> until
      end

    Swoosh.Email.new()
    |> to(user.email)
    |> subject(dgettext("two_factor", "Sign-in paused after wrong passwords"))
    |> text_body(
      dgettext(
        "two_factor",
        """
        Hello,

        someone entered several wrong passwords for your account %{email}. To protect it, sign-in is paused until %{until}. After that you can sign in as usual.

        If this was not you, change your password and set up two-factor sign-in in your account settings.
        """,
        email: user.email,
        until: Calendar.strftime(local, "%d.%m.%Y, %H:%M:%S (%z)")
      )
    )
  end

  def build(user, kind, _args), do: build(user, kind)

  defp config(), do: Application.get_env(:keila, Keila.Auth.Emails, [])
  defp from_email(), do: config() |> Keyword.fetch!(:from_email)
end
