defmodule Keila.TwoFactor do
  @moduledoc """
  Two-factor sign-in with an authenticator app and recovery codes (ADR 0013).

  A user turns the second factor on in the account settings:
  `start_setup/1` creates an unconfirmed secret, `confirm_setup/3` saves it
  after a valid code and returns the recovery codes, which are shown once.

  At sign-in, `verify/3` checks a six-digit code or a recovery code. It
  accepts one time step before and after the current one, refuses a step
  that was already used, and locks the code step for 15 minutes after five
  wrong codes. The counter and the lock are stored in the database.
  """

  import Ecto.Query
  alias Keila.Repo
  alias Keila.Auth.User
  alias Keila.TwoFactor.{RecoveryCode, SecondFactor, Vault}

  @period 30
  @max_failed_attempts 5
  @lock_minutes 15
  @recovery_code_count 10
  @recovery_alphabet ~c"abcdefghjkmnpqrstuvwxyz23456789"
  @recovery_code_length 10
  @issuer "Eventletter"

  @doc """
  The operator setting `TWO_FACTOR`: `:optional` (default), `:required` or
  `:off`.
  """
  @spec mode() :: :optional | :required | :off
  def mode() do
    case Application.get_env(:keila, __MODULE__, [])[:mode] do
      mode when mode in [:optional, :required, :off] -> mode
      _ -> :optional
    end
  end

  @doc """
  Returns `true` if the sign-in of the user needs a step after the password:
  the code, or in the required mode the setup of a second factor.
  """
  @spec sign_in_step?(User.id()) :: boolean()
  def sign_in_step?(user_id) do
    case mode() do
      :off -> false
      :required -> true
      :optional -> enabled?(user_id)
    end
  end

  @doc "Number of failed codes after which the code step is locked."
  def max_failed_attempts, do: @max_failed_attempts

  @doc "Minutes the code step stays locked."
  def lock_minutes, do: @lock_minutes

  @doc """
  Returns `true` if the user has a confirmed second factor.
  """
  @spec enabled?(User.id()) :: boolean()
  def enabled?(user_id) do
    from(f in SecondFactor, where: f.user_id == ^user_id and not is_nil(f.confirmed_at))
    |> Repo.exists?()
  end

  @doc """
  Starts a new setup for the user: creates a random 160-bit secret and keeps
  it encrypted as an unconfirmed second factor. An unfinished earlier setup
  is replaced. Returns `{:error, :already_enabled}` if the user already has a
  confirmed second factor.
  """
  @spec start_setup(User.id()) :: {:ok, binary()} | {:error, :already_enabled}
  def start_setup(user_id) do
    Repo.transaction(fn ->
      case get_second_factor(user_id, lock: true) do
        %SecondFactor{confirmed_at: %DateTime{}} ->
          Repo.rollback(:already_enabled)

        existing ->
          if existing, do: Repo.delete!(existing)
          secret = NimbleTOTP.secret()

          %SecondFactor{user_id: user_id, encrypted_secret: Vault.encrypt(secret)}
          |> Repo.insert!()

          secret
      end
    end)
  end

  @doc """
  Returns the secret of an unfinished setup, so the setup page can be shown
  again, or `nil`.
  """
  @spec pending_secret(User.id()) :: binary() | nil
  def pending_secret(user_id) do
    with %SecondFactor{confirmed_at: nil} = factor <- get_second_factor(user_id),
         {:ok, secret} <- Vault.decrypt(factor.encrypted_secret) do
      secret
    else
      _ -> nil
    end
  end

  @doc """
  Returns the `otpauth://` URI for an authenticator app.
  """
  @spec otpauth_uri(User.t(), binary()) :: String.t()
  def otpauth_uri(%User{email: email}, secret) do
    NimbleTOTP.otpauth_uri("#{@issuer}:#{email}", secret, issuer: @issuer)
  end

  @doc """
  Renders the URI as an SVG QR code on the server.
  """
  @spec qr_svg(String.t()) :: String.t()
  def qr_svg(uri) do
    uri
    |> EQRCode.encode(:m)
    |> EQRCode.svg(width: 224, viewbox: true, background_color: "#ffffff")
  end

  @doc """
  The secret in Base32 groups of four, for typing it into an app by hand.
  """
  @spec format_secret(binary()) :: String.t()
  def format_secret(secret) do
    secret
    |> Base.encode32(padding: false)
    |> String.graphemes()
    |> Enum.chunk_every(4)
    |> Enum.map_join(" ", &Enum.join/1)
  end

  @doc """
  Confirms an unfinished setup with a current code. On success the second
  factor is active and ten new recovery codes are returned in plain text;
  they are not stored in plain text and cannot be shown again.
  """
  @spec confirm_setup(User.id(), String.t(), DateTime.t()) ::
          {:ok, [String.t()]} | {:error, :invalid_code | :locked | :no_setup}
  def confirm_setup(user_id, code, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    result =
      Repo.transaction(fn ->
        case get_second_factor(user_id, lock: true) do
          %SecondFactor{confirmed_at: nil} = factor ->
            with :ok <- check_lock(factor, now),
                 {:ok, step} <- match_totp(factor, code, now) do
              factor
              |> Ecto.Changeset.change(
                confirmed_at: now,
                last_used_step: step,
                failed_attempts: 0,
                locked_until: nil
              )
              |> Repo.update!()

              replace_recovery_codes(user_id, now)
            else
              {:error, :locked} -> Repo.rollback(:locked)
              {:error, :invalid_code} -> {:failed, register_failure(factor, now)}
            end

          _ ->
            Repo.rollback(:no_setup)
        end
      end)

    case result do
      {:ok, {:failed, _}} -> {:error, :invalid_code}
      other -> other
    end
  end

  @doc """
  Checks a six-digit code or a recovery code at sign-in.

  Returns `{:ok, :totp}`, `{:ok, :recovery_code}`, `{:error, :invalid_code}`,
  `{:error, :locked}` or `{:error, :not_enabled}`. The lock is checked before
  the code is compared.
  """
  @spec verify(User.id(), String.t(), DateTime.t()) ::
          {:ok, :totp | :recovery_code} | {:error, :invalid_code | :locked | :not_enabled}
  def verify(user_id, input, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    result =
      Repo.transaction(fn ->
        case get_second_factor(user_id, lock: true) do
          %SecondFactor{confirmed_at: %DateTime{}} = factor ->
            with :ok <- check_lock(factor, now),
                 {:ok, kind} <- match_code(factor, input, now) do
              kind
            else
              {:error, :locked} -> Repo.rollback(:locked)
              {:error, :invalid_code} -> {:failed, register_failure(factor, now)}
            end

          _ ->
            Repo.rollback(:not_enabled)
        end
      end)

    case result do
      {:ok, {:failed, _}} -> {:error, :invalid_code}
      other -> other
    end
  end

  @doc """
  Creates ten new recovery codes and deletes the old ones.
  """
  @spec regenerate_recovery_codes(User.id(), DateTime.t()) ::
          {:ok, [String.t()]} | {:error, :not_enabled}
  def regenerate_recovery_codes(user_id, now \\ DateTime.utc_now()) do
    if enabled?(user_id) do
      Repo.transaction(fn -> replace_recovery_codes(user_id, DateTime.truncate(now, :second)) end)
    else
      {:error, :not_enabled}
    end
  end

  @doc """
  Number of unused recovery codes of the user.
  """
  @spec recovery_codes_left(User.id()) :: non_neg_integer()
  def recovery_codes_left(user_id) do
    from(c in RecoveryCode, where: c.user_id == ^user_id and is_nil(c.used_at))
    |> Repo.aggregate(:count)
  end

  @doc """
  Removes the second factor and the recovery codes of the user. Used when
  the user turns it off (after checking password and code) and by the
  operator's reset command.
  """
  @spec disable(User.id()) :: :ok
  def disable(user_id) do
    Repo.transaction(fn ->
      from(c in RecoveryCode, where: c.user_id == ^user_id) |> Repo.delete_all()
      from(f in SecondFactor, where: f.user_id == ^user_id) |> Repo.delete_all()
    end)

    :ok
  end

  # Codes

  defp match_code(factor, input, now) do
    normalized = normalize(input)

    cond do
      String.match?(normalized, ~r/\A[0-9]{6}\z/) ->
        match_totp(factor, normalized, now)

      String.length(normalized) == @recovery_code_length ->
        match_recovery_code(factor, normalized, now)

      true ->
        {:error, :invalid_code}
    end
    |> case do
      {:ok, step} when is_integer(step) ->
        factor
        |> Ecto.Changeset.change(last_used_step: step, failed_attempts: 0, locked_until: nil)
        |> Repo.update!()

        {:ok, :totp}

      {:ok, :recovery_code} ->
        factor
        |> Ecto.Changeset.change(failed_attempts: 0, locked_until: nil)
        |> Repo.update!()

        {:ok, :recovery_code}

      error ->
        error
    end
  end

  defp match_totp(factor, code, now) do
    code = normalize(code)

    with true <- String.match?(code, ~r/\A[0-9]{6}\z/),
         {:ok, secret} <- Vault.decrypt(factor.encrypted_secret) do
      current = div(DateTime.to_unix(now), @period)

      # Every candidate is compared, so the time does not depend on which
      # step matched.
      matches =
        (current - 1)..(current + 1)
        |> Enum.filter(&(is_nil(factor.last_used_step) or &1 > factor.last_used_step))
        |> Enum.map(&{&1, NimbleTOTP.verification_code(secret, time: &1 * @period)})
        |> Enum.filter(fn {_step, expected} -> Plug.Crypto.secure_compare(expected, code) end)
        |> Enum.map(fn {step, _expected} -> step end)

      case matches do
        [] -> {:error, :invalid_code}
        steps -> {:ok, Enum.max(steps)}
      end
    else
      _ -> {:error, :invalid_code}
    end
  end

  defp match_recovery_code(factor, code, now) do
    codes =
      from(c in RecoveryCode, where: c.user_id == ^factor.user_id and is_nil(c.used_at))
      |> Repo.all()

    case Enum.find(codes, &Argon2.verify_pass(code, &1.code_hash)) do
      nil ->
        if codes == [], do: Argon2.no_user_verify()
        {:error, :invalid_code}

      recovery_code ->
        recovery_code |> Ecto.Changeset.change(used_at: now) |> Repo.update!()
        {:ok, :recovery_code}
    end
  end

  defp normalize(input) when is_binary(input) do
    input |> String.downcase() |> String.replace(~r/[^a-z0-9]/, "")
  end

  defp normalize(_), do: ""

  # Attempt limit

  defp check_lock(%SecondFactor{locked_until: %DateTime{} = until}, now) do
    if DateTime.compare(until, now) == :gt, do: {:error, :locked}, else: :ok
  end

  defp check_lock(_factor, _now), do: :ok

  # The counter is reset only by a correct code. After the lock has expired,
  # one more wrong code locks the step again. Each new lock sends a notice
  # to the user.
  defp register_failure(factor, now) do
    attempts = factor.failed_attempts + 1
    lock? = attempts >= @max_failed_attempts

    locked_until =
      if lock?,
        do: DateTime.add(now, @lock_minutes * 60, :second),
        else: factor.locked_until

    factor =
      factor
      |> Ecto.Changeset.change(failed_attempts: attempts, locked_until: locked_until)
      |> Repo.update!()

    if lock?, do: Keila.TwoFactor.NoticeWorker.enqueue(factor.user_id, :locked)

    factor
  end

  # Recovery codes

  defp replace_recovery_codes(user_id, now) do
    from(c in RecoveryCode, where: c.user_id == ^user_id) |> Repo.delete_all()

    codes = for _ <- 1..@recovery_code_count, do: random_recovery_code()

    rows =
      Enum.map(codes, fn code ->
        %{
          user_id: user_id,
          code_hash: Argon2.hash_pwd_salt(code),
          inserted_at: now,
          updated_at: now
        }
      end)

    Repo.insert_all(RecoveryCode, rows)

    Enum.map(codes, &format_recovery_code/1)
  end

  # Characters are drawn from a cryptographically secure source. Bytes at or
  # above the largest multiple of the alphabet size are skipped, so every
  # character is equally likely.
  defp random_recovery_code(acc \\ []) do
    size = length(@recovery_alphabet)
    limit = div(256, size) * size

    if length(acc) >= @recovery_code_length do
      acc |> Enum.take(@recovery_code_length) |> List.to_string()
    else
      chars =
        for <<byte <- :crypto.strong_rand_bytes(16)>>, byte < limit do
          Enum.at(@recovery_alphabet, rem(byte, size))
        end

      random_recovery_code(acc ++ chars)
    end
  end

  defp format_recovery_code(code) do
    {first, second} = String.split_at(code, div(@recovery_code_length, 2))
    first <> "-" <> second
  end

  defp get_second_factor(user_id, opts \\ []) do
    query = from(f in SecondFactor, where: f.user_id == ^user_id)
    query = if opts[:lock], do: lock(query, "FOR UPDATE"), else: query
    Repo.one(query)
  end
end
