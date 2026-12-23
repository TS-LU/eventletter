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
  alias Keila.Auth.{Token, User}
  alias Keila.TwoFactor.{NoticeWorker, Passkey, RecoveryCode, SecondFactor, Vault}

  @period 30
  @max_failed_attempts 5
  @lock_minutes 15
  @recovery_code_count 10
  @recovery_alphabet ~c"abcdefghjkmnpqrstuvwxyz23456789"
  @recovery_code_length 10
  @setup_minutes 15
  @issuer "EventLetter"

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
  Returns `true` if a correct password is not enough for the user: the
  second factor is on and the instance does not have `TWO_FACTOR=off`.
  Used for the sign-in and for changing the password.
  """
  @spec code_required?(User.id()) :: boolean()
  def code_required?(user_id), do: mode() != :off and enabled?(user_id)

  @doc """
  Starts a new setup for the user: creates a random 160-bit secret and keeps
  it encrypted as an unconfirmed second factor. An unfinished earlier setup
  is replaced. Returns the id of the setup and the secret, or
  `{:error, :already_enabled}` if the user already has a confirmed second
  factor.

  The caller keeps the setup id in the session that checked the password.
  `pending_secret/3` and `confirm_setup/4` only work with this id and for
  #{@setup_minutes} minutes, so another session of the same user can neither
  see the secret nor finish the setup.
  """
  @spec start_setup(User.id()) ::
          {:ok, %{id: SecondFactor.id(), secret: binary()}} | {:error, :already_enabled}
  def start_setup(user_id) do
    Repo.transaction(fn ->
      lock_user(user_id)

      case get_second_factor(user_id) do
        %SecondFactor{confirmed_at: %DateTime{}} ->
          Repo.rollback(:already_enabled)

        existing ->
          if existing, do: Repo.delete!(existing)
          secret = NimbleTOTP.secret()

          factor =
            %SecondFactor{user_id: user_id, encrypted_secret: Vault.encrypt(secret)}
            |> Repo.insert!()

          %{id: factor.id, secret: secret}
      end
    end)
  end

  @doc """
  Returns the secret of the unfinished setup `setup_id`, so the setup page
  can be shown again, or `nil` if there is no such setup or it has expired.
  """
  @spec pending_secret(User.id(), SecondFactor.id() | nil, DateTime.t()) :: binary() | nil
  def pending_secret(user_id, setup_id, now \\ DateTime.utc_now())

  def pending_secret(_user_id, nil, _now), do: nil

  def pending_secret(user_id, setup_id, now) do
    with %SecondFactor{} = factor <- get_second_factor(user_id),
         true <- pending_setup?(factor, setup_id, now),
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
  Returns `true` if the user has an unfinished setup.
  """
  @spec setup_started?(User.id()) :: boolean()
  def setup_started?(user_id) do
    from(f in SecondFactor, where: f.user_id == ^user_id and is_nil(f.confirmed_at))
    |> Repo.exists?()
  end

  @doc """
  Returns `true` if the confirmed secret of the user cannot be decrypted,
  for example after `SECRET_KEY_BASE` was changed. The user can then sign
  in only with a recovery code and replace the second factor with
  `replace_with_recovery_code/3`.
  """
  @spec secret_unreadable?(User.id()) :: boolean()
  def secret_unreadable?(user_id) do
    case get_second_factor(user_id) do
      %SecondFactor{confirmed_at: %DateTime{}} = factor ->
        Vault.decrypt(factor.encrypted_secret) == :error

      _ ->
        false
    end
  end

  @doc """
  Replaces the second factor with a new one, for a lost phone or a secret
  that cannot be decrypted any more. Needs an unused recovery code (the
  caller checks the password); a code from the app is not accepted. The old
  secret and the recovery codes are removed and a new setup is started as
  with `start_setup/1`. Until it is confirmed, the user has no confirmed
  second factor; with `TWO_FACTOR=required` the next sign-in asks for the
  setup again. Unlike turning it off, this is also allowed with
  `TWO_FACTOR=required`. The user gets the "turned off" notice, and the
  "turned on" notice after the new setup is confirmed.
  """
  @spec replace_with_recovery_code(User.id(), String.t(), DateTime.t()) ::
          {:ok, %{id: SecondFactor.id(), secret: binary()}}
          | {:error, :invalid_code | :locked | :not_enabled}
  def replace_with_recovery_code(user_id, recovery_code, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    Repo.transaction(fn ->
      lock_user(user_id)

      with {:ok, :recovery_code} <- do_verify(user_id, recovery_code, now, recovery_only: true) do
        from(c in RecoveryCode, where: c.user_id == ^user_id) |> Repo.delete_all()
        # The lost device may hold a passkey, so passkeys end with the entry.
        from(p in Passkey, where: p.user_id == ^user_id) |> Repo.delete_all()
        from(f in SecondFactor, where: f.user_id == ^user_id) |> Repo.delete_all()
        # Until the new entry is confirmed the second factor is off; the
        # confirmation sends the "turned on" notice.
        NoticeWorker.enqueue(user_id, :disabled)
        secret = NimbleTOTP.secret()

        factor =
          %SecondFactor{user_id: user_id, encrypted_secret: Vault.encrypt(secret)}
          |> Repo.insert!()

        {:ok, %{id: factor.id, secret: secret}}
      end
    end)
    |> unwrap()
  end

  @doc """
  Confirms the unfinished setup `setup_id` with a current code. On success
  the second factor is active, the notice email is queued in the same
  transaction, and ten new recovery codes are returned in plain text; they
  are not stored in plain text and cannot be shown again.
  """
  @spec confirm_setup(User.id(), SecondFactor.id() | nil, String.t(), DateTime.t()) ::
          {:ok, [String.t()]} | {:error, :invalid_code | :locked | :no_setup}
  def confirm_setup(user_id, setup_id, code, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    Repo.transaction(fn ->
      lock_user(user_id)
      do_confirm_setup(user_id, setup_id, code, now)
    end)
    |> unwrap()
  end

  @doc """
  Finishes the setup at sign-in with `TWO_FACTOR=required`. Like
  `confirm_setup/4`, and in the same transaction the `auth.two_factor`
  token of the sign-in is locked, checked and deleted. Returns
  `{:error, :expired}` if the token is no longer valid, so only one request
  can finish a sign-in.
  """
  @spec complete_required_setup(String.t(), SecondFactor.id() | nil, String.t(), DateTime.t()) ::
          {:ok, User.id(), [String.t()]}
          | {:error, :expired | :invalid_code | :locked | :no_setup}
  def complete_required_setup(token_key, setup_id, code, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    Repo.transaction(fn ->
      with %Token{} = token <- lock_code_step_token(token_key) || {:error, :expired},
           _ <- lock_user(token.user_id),
           {:ok, codes} <- do_confirm_setup(token.user_id, setup_id, code, now) do
        Repo.delete!(token)
        {:ok, token.user_id, codes}
      end
    end)
    |> unwrap()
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

    Repo.transaction(fn -> do_verify(user_id, input, now) end)
    |> unwrap()
  end

  @doc """
  Finishes the code step at sign-in. In one transaction the `auth.two_factor`
  token is locked and checked, the code is verified, and the token is
  deleted. Returns `{:error, :expired}` if the token is no longer valid, for
  example because a parallel request already used it; then no session may
  start. After a recovery code the notice email is queued in the same
  transaction.
  """
  @spec complete_sign_in(String.t(), String.t(), DateTime.t()) ::
          {:ok, User.id(), :totp | :recovery_code}
          | {:error, :expired | :invalid_code | :locked | :not_enabled}
  def complete_sign_in(token_key, input, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    Repo.transaction(fn ->
      with %Token{} = token <- lock_code_step_token(token_key) || {:error, :expired},
           {:ok, kind} <- do_verify(token.user_id, input, now) do
        Repo.delete!(token)
        if kind == :recovery_code, do: NoticeWorker.enqueue(token.user_id, :recovery_code_used)
        {:ok, token.user_id, kind}
      end
    end)
    |> unwrap()
  end

  @doc """
  Creates ten new recovery codes and deletes the old ones. The user row is
  locked, so parallel requests leave exactly one set of codes.
  """
  @spec regenerate_recovery_codes(User.id(), DateTime.t()) ::
          {:ok, [String.t()]} | {:error, :not_enabled}
  def regenerate_recovery_codes(user_id, now \\ DateTime.utc_now()) do
    Repo.transaction(fn ->
      lock_user(user_id)

      case get_second_factor(user_id) do
        %SecondFactor{confirmed_at: %DateTime{}} ->
          {:ok, replace_recovery_codes(user_id, DateTime.truncate(now, :second))}

        _ ->
          {:error, :not_enabled}
      end
    end)
    |> unwrap()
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
      lock_user(user_id)
      from(c in RecoveryCode, where: c.user_id == ^user_id) |> Repo.delete_all()
      from(p in Passkey, where: p.user_id == ^user_id) |> Repo.delete_all()
      from(f in SecondFactor, where: f.user_id == ^user_id) |> Repo.delete_all()
    end)

    :ok
  end

  @doc """
  Removes the second factor of another user on behalf of the operator: by
  the release command or by an instance administrator in the user
  management. In one transaction the secret and the recovery codes are
  deleted, all sessions of the user and a started code step end, and the
  notice email is queued (not with `TWO_FACTOR=off`).

  Returns `{:error, :not_enabled}` if the user has no second factor and no
  started setup.
  """
  @spec reset_by_operator(User.id()) :: :ok | {:error, :not_enabled}
  def reset_by_operator(user_id) do
    Repo.transaction(fn ->
      lock_user(user_id)

      if enabled?(user_id) or setup_started?(user_id) do
        from(c in RecoveryCode, where: c.user_id == ^user_id) |> Repo.delete_all()
        from(p in Passkey, where: p.user_id == ^user_id) |> Repo.delete_all()
        from(f in SecondFactor, where: f.user_id == ^user_id) |> Repo.delete_all()

        from(t in Token,
          where: t.user_id == ^user_id and t.scope in ["web.session", "auth.two_factor"]
        )
        |> Repo.delete_all()

        if mode() != :off, do: NoticeWorker.enqueue(user_id, :reset)
        :ok
      else
        Repo.rollback(:not_enabled)
      end
    end)
    |> case do
      {:ok, :ok} -> :ok
      {:error, :not_enabled} -> {:error, :not_enabled}
    end
  end

  # Steps inside a transaction. They return errors as values, so the failed
  # attempt counter is kept when a code is wrong.

  defp do_confirm_setup(user_id, setup_id, code, now) do
    case get_second_factor(user_id, lock: true) do
      %SecondFactor{} = factor ->
        with true <- pending_setup?(factor, setup_id, now) || {:error, :no_setup},
             :ok <- check_lock(factor, now),
             {:ok, step} <- match_totp(factor, code, now) do
          factor
          |> Ecto.Changeset.change(
            confirmed_at: now,
            last_used_step: step,
            failed_attempts: 0,
            locked_until: nil
          )
          |> Repo.update!()

          codes = replace_recovery_codes(user_id, now)
          NoticeWorker.enqueue(user_id, :enabled)
          {:ok, codes}
        else
          {:error, :invalid_code} ->
            register_failure(factor, now)
            {:error, :invalid_code}

          error ->
            error
        end

      nil ->
        {:error, :no_setup}
    end
  end

  defp do_verify(user_id, input, now, opts \\ []) do
    case get_second_factor(user_id, lock: true) do
      %SecondFactor{confirmed_at: %DateTime{}} = factor ->
        with :ok <- check_lock(factor, now),
             {:ok, kind} <- match_code(factor, input, now, opts) do
          {:ok, kind}
        else
          {:error, :invalid_code} ->
            register_failure(factor, now)
            {:error, :invalid_code}

          error ->
            error
        end

      _ ->
        {:error, :not_enabled}
    end
  end

  defp pending_setup?(%SecondFactor{confirmed_at: nil} = factor, setup_id, now)
       when not is_nil(setup_id) do
    expires_at = DateTime.add(factor.inserted_at, @setup_minutes * 60, :second)
    factor.id == setup_id and DateTime.compare(expires_at, now) == :gt
  end

  defp pending_setup?(_factor, _setup_id, _now), do: false

  defp unwrap({:ok, result}), do: result
  defp unwrap({:error, _} = error), do: error

  # Codes

  defp match_code(factor, input, now, opts) do
    normalized = normalize(input)

    cond do
      String.match?(normalized, ~r/\A[0-9]{6}\z/) and not Keyword.get(opts, :recovery_only, false) ->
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

    if lock?, do: NoticeWorker.enqueue(factor.user_id, :locked)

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

  # Every change to the second factor or the recovery codes of a user first
  # locks the user row, so these changes run one after another, also when
  # the user has no second factor row yet.
  defp lock_user(user_id) do
    from(u in User, where: u.id == ^user_id, lock: "FOR UPDATE", select: u.id)
    |> Repo.one()
  end

  @doc false
  # Runs `fun` as one attempt at the second factor with the lock and the
  # counter of the code step (ADR 0014). `fun` returns `{:ok, result}` or
  # `{:error, :invalid_passkey}`; the second counts as a wrong try. Must be
  # called inside a transaction, and errors are returned as values so the
  # counter is kept.
  def attempt(user_id, now, fun) do
    case get_second_factor(user_id, lock: true) do
      %SecondFactor{confirmed_at: %DateTime{}} = factor ->
        with :ok <- check_lock(factor, now) do
          case fun.() do
            {:ok, result} ->
              factor
              |> Ecto.Changeset.change(failed_attempts: 0, locked_until: nil)
              |> Repo.update!()

              {:ok, result}

            {:error, :invalid_passkey} ->
              register_failure(factor, now)
              {:error, :invalid_passkey}
          end
        end

      _ ->
        {:error, :not_enabled}
    end
  end

  @doc false
  # Waits for an attempt at the second factor that is under way. Must be called
  # inside a transaction.
  def lock_attempts(user_id), do: get_second_factor(user_id, lock: true)

  @doc false
  def lock_code_step_token(key) when is_binary(key) do
    Token.find_token_query(key, "auth.two_factor")
    |> lock("FOR UPDATE")
    |> Repo.one()
  end

  def lock_code_step_token(_key), do: nil

  defp get_second_factor(user_id, opts \\ []) do
    query = from(f in SecondFactor, where: f.user_id == ^user_id)
    query = if opts[:lock], do: lock(query, "FOR UPDATE"), else: query
    Repo.one(query)
  end
end
