defmodule Keila.TwoFactor.Passkeys do
  @moduledoc """
  Passkeys (WebAuthn) as a further second factor (ADR 0014).

  A passkey can only be added once the second factor of the user is on, so
  the lock counter and the recovery codes stay on the row of that factor
  (`Keila.TwoFactor`). A wrong passkey counts as a wrong code, and five wrong
  tries lock the step.

  A challenge is a token in the database (scope `auth.passkey_challenge`),
  bound to the user, valid for 5 minutes, and deleted when it is used, also
  when the check fails. A user has at most one open challenge of each kind. The browser gets the options from
  `registration_options/1` and `authentication_options/1`; all binary values
  go over the wire as base64url.

  The checks (challenge, origin, relying party id, signature, user presence
  and verification) are done by the `wax_` library. This module adds the
  sign count: a counter that does not grow is refused when either counter is
  above zero (passkeys that are synchronised by the platform always send
  zero). No attestation is asked for.
  """

  import Ecto.Query
  alias Keila.{Auth, Repo}
  alias Keila.Auth.{Token, User}
  alias Keila.TwoFactor
  alias Keila.TwoFactor.Passkey

  @scope "auth.passkey_challenge"
  @challenge_seconds 300
  @max_passkeys 10
  @max_name_length 60
  # ES256 and RS256, what browsers and Windows Hello offer
  @cose_algs [-7, -257]

  @type params :: %{optional(String.t()) => String.t()}

  @doc "Maximum number of passkeys of one user."
  def max_passkeys, do: @max_passkeys

  @doc """
  The origin and the relying party id, taken from the address of the
  server. A passkey is bound to this host name.
  """
  @spec relying_party() :: %{origin: String.t(), id: String.t()}
  def relying_party() do
    url = KeilaWeb.Endpoint.url()
    %{origin: url, id: URI.parse(url).host}
  end

  @doc "The passkeys of the user, oldest first."
  @spec list(User.id()) :: [Passkey.t()]
  def list(user_id) do
    from(p in Passkey, where: p.user_id == ^user_id, order_by: [asc: p.inserted_at, asc: p.id])
    |> Repo.all()
  end

  @doc "Number of passkeys of the user."
  @spec count(User.id()) :: non_neg_integer()
  def count(user_id) do
    from(p in Passkey, where: p.user_id == ^user_id) |> Repo.aggregate(:count)
  end

  @doc """
  Deletes a passkey of the user. Returns `{:error, :not_found}` for the
  passkey of another user.
  """
  @spec delete(User.id(), Passkey.id()) :: :ok | {:error, :not_found}
  def delete(user_id, passkey_id) do
    case from(p in Passkey, where: p.user_id == ^user_id and p.id == ^passkey_id)
         |> Repo.delete_all() do
      {1, _} -> :ok
      {0, _} -> {:error, :not_found}
    end
  end

  @doc """
  Starts the registration of a passkey. Returns the key of the challenge,
  which the caller keeps in the session, and the options for
  `navigator.credentials.create`. Needs a confirmed second factor.
  """
  @spec registration_options(User.t()) ::
          {:ok, %{key: String.t(), options: map()}}
          | {:error, :not_enabled | :too_many}
  def registration_options(%User{id: user_id} = user) do
    cond do
      not TwoFactor.enabled?(user_id) ->
        {:error, :not_enabled}

      count(user_id) >= @max_passkeys ->
        {:error, :too_many}

      true ->
        rp = relying_party()
        challenge = Wax.new_registration_challenge(wax_options(rp))
        {:ok, token} = store_challenge(user_id, challenge)

        options = %{
          challenge: b64(challenge.bytes),
          rp: %{id: rp.id, name: "EventLetter"},
          user: %{id: b64(to_string(user_id)), name: user.email, displayName: user.email},
          pubKeyCredParams: Enum.map(@cose_algs, &%{type: "public-key", alg: &1}),
          timeout: @challenge_seconds * 1000,
          attestation: "none",
          excludeCredentials: Enum.map(list(user_id), &credential_descriptor/1),
          authenticatorSelection: %{
            residentKey: "discouraged",
            userVerification: challenge.user_verification
          }
        }

        {:ok, %{key: token.key, options: options}}
    end
  end

  @doc """
  Saves the passkey the browser created. `params` has the keys
  `"attestationObject"` and `"clientDataJSON"` (base64url). The challenge is
  used up in every case.

  Returns `{:error, :expired}` for an unknown, used or old challenge,
  `{:error, :invalid}` if a check of the library fails, `{:error,
  :already_registered}` for a passkey that exists, and `{:error, :not_enabled}`
  or `{:error, :too_many}`.
  """
  @spec register(User.id(), String.t() | nil, params(), String.t() | nil) ::
          {:ok, Passkey.t()}
          | {:error, :expired | :invalid | :already_registered | :not_enabled | :too_many}
  def register(user_id, challenge_key, params, name) do
    # Taken outside the transaction, so that a failed check does not bring the
    # challenge back.
    with {:ok, data} <- take_challenge(user_id, challenge_key, "attestation") do
      insert_passkey(user_id, data, params, name)
    end
  end

  defp insert_passkey(user_id, data, params, name) do
    Repo.transaction(fn ->
      with :ok <- check_registrable(user_id),
           {:ok, attestation} <- decode64(params["attestationObject"]),
           {:ok, client_data} <- decode64(params["clientDataJSON"]),
           challenge = rebuild_challenge(data, :attestation, []),
           {:ok, {auth_data, _result}} <- wax(Wax.register(attestation, client_data, challenge)) do
        credential = auth_data.attested_credential_data

        %Passkey{
          user_id: user_id,
          credential_id: credential.credential_id,
          public_key: :erlang.term_to_binary(credential.credential_public_key),
          sign_count: auth_data.sign_count,
          name: clean_name(name),
          last_used_at: nil
        }
        |> Ecto.Changeset.change()
        |> Ecto.Changeset.unique_constraint(:credential_id)
        |> Repo.insert()
        |> case do
          {:ok, passkey} -> passkey
          {:error, _} -> Repo.rollback(:already_registered)
        end
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Starts the check of a passkey at sign-in. Returns the key of the
  challenge and the options for `navigator.credentials.get`.
  """
  @spec authentication_options(User.id()) ::
          {:ok, %{key: String.t(), options: map()}} | {:error, :no_passkeys}
  def authentication_options(user_id) do
    case list(user_id) do
      [] ->
        {:error, :no_passkeys}

      passkeys ->
        rp = relying_party()

        challenge =
          Wax.new_authentication_challenge(
            wax_options(rp) ++ [allow_credentials: Enum.map(passkeys, &credential/1)]
          )

        {:ok, token} = store_challenge(user_id, challenge)

        options = %{
          challenge: b64(challenge.bytes),
          rpId: rp.id,
          timeout: @challenge_seconds * 1000,
          userVerification: challenge.user_verification,
          allowCredentials: Enum.map(passkeys, &credential_descriptor/1)
        }

        {:ok, %{key: token.key, options: options}}
    end
  end

  @doc """
  Checks the answer of the browser. `params` has the keys `"id"` (the
  credential id), `"authenticatorData"`, `"clientDataJSON"` and `"signature"`
  (all base64url).

  Returns `{:ok, passkey}`, `{:error, :invalid_passkey}` (counts as a wrong
  try), `{:error, :locked}`, `{:error, :expired}` (no usable challenge, not
  counted) or `{:error, :not_enabled}`. The lock is checked before the
  signature.
  """
  @spec verify(User.id(), String.t() | nil, params(), DateTime.t()) ::
          {:ok, Passkey.t()}
          | {:error, :invalid_passkey | :locked | :expired | :not_enabled}
  def verify(user_id, challenge_key, params, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    Repo.transaction(fn -> do_verify(user_id, challenge_key, params, now) end)
    |> unwrap()
  end

  @doc """
  Finishes the second step at sign-in with a passkey, like
  `Keila.TwoFactor.complete_sign_in/3` does with a code: in one transaction
  the `auth.two_factor` token is locked and checked, the passkey is verified
  and the token is deleted.
  """
  @spec complete_sign_in(String.t(), String.t() | nil, params(), DateTime.t()) ::
          {:ok, User.id(), :passkey}
          | {:error, :expired | :invalid_passkey | :locked | :not_enabled}
  def complete_sign_in(token_key, challenge_key, params, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    Repo.transaction(fn ->
      with %Token{} = token <- TwoFactor.lock_code_step_token(token_key) || {:error, :expired},
           {:ok, _passkey} <- do_verify(token.user_id, challenge_key, params, now) do
        Repo.delete!(token)
        {:ok, token.user_id, :passkey}
      end
    end)
    |> unwrap()
  end

  # Steps inside a transaction

  defp do_verify(user_id, challenge_key, params, now) do
    with {:ok, data} <- take_challenge(user_id, challenge_key, "authentication") do
      TwoFactor.attempt(user_id, now, fn -> check_assertion(user_id, data, params, now) end)
    end
  end

  defp check_assertion(user_id, data, params, now) do
    passkeys = list(user_id)

    with {:ok, credential_id} <- decode64(params["id"]),
         {:ok, auth_data_bin} <- decode64(params["authenticatorData"]),
         {:ok, client_data} <- decode64(params["clientDataJSON"]),
         {:ok, signature} <- decode64(params["signature"]),
         %Passkey{} = passkey <-
           Enum.find(passkeys, &(&1.credential_id == credential_id)) || :invalid,
         challenge =
           rebuild_challenge(data, :authentication,
             allow_credentials: Enum.map(passkeys, &credential/1)
           ),
         {:ok, auth_data} <-
           wax(Wax.authenticate(credential_id, auth_data_bin, signature, client_data, challenge)),
         :ok <- check_counter(passkey.sign_count, auth_data.sign_count) do
      passkey
      |> Ecto.Changeset.change(sign_count: auth_data.sign_count, last_used_at: now)
      |> Repo.update!()
      |> then(&{:ok, &1})
    else
      _ -> {:error, :invalid_passkey}
    end
  end

  # A counter that does not grow can mean a cloned authenticator. Passkeys
  # that are synchronised by the platform always send zero.
  defp check_counter(0, 0), do: :ok
  defp check_counter(stored, new) when new > stored, do: :ok
  defp check_counter(_stored, _new), do: {:error, :counter}

  defp check_registrable(user_id) do
    cond do
      not TwoFactor.enabled?(user_id) -> {:error, :not_enabled}
      count(user_id) >= @max_passkeys -> {:error, :too_many}
      true -> :ok
    end
  end

  # Challenges

  defp wax_options(rp) do
    [
      origin: rp.origin,
      rp_id: rp.id,
      attestation: "none",
      user_verification: user_verification(),
      allowed_cose_algs: @cose_algs,
      timeout: @challenge_seconds
    ]
  end

  # With `TWO_FACTOR=required` a passkey counts only with user verification
  # (device PIN or biometrics).
  defp user_verification do
    if TwoFactor.mode() == :required, do: "required", else: "preferred"
  end

  defp store_challenge(user_id, %Wax.Challenge{} = challenge) do
    type = if challenge.type == :attestation, do: "attestation", else: "authentication"

    # One open challenge per user and purpose, so repeated requests do not
    # fill the table.
    delete_challenges(user_id, type)

    Auth.create_token(%{
      scope: @scope,
      user_id: user_id,
      expires_at:
        DateTime.add(DateTime.utc_now(), @challenge_seconds, :second)
        |> DateTime.truncate(:second),
      data: %{
        "type" => type,
        "bytes" => Base.encode64(challenge.bytes),
        "issued_at" => challenge.issued_at,
        "user_verification" => challenge.user_verification
      }
    })
  end

  defp delete_challenges(user_id, type) do
    from(t in Token,
      where: t.user_id == ^user_id and t.scope == @scope,
      where: fragment("?->>'type' = ?", t.data, ^type)
    )
    |> Repo.delete_all()
  end

  # The challenge is deleted when it is read, so it works once.
  defp take_challenge(user_id, key, type) when is_binary(key) do
    case Auth.find_and_delete_token(key, @scope) do
      %Token{user_id: ^user_id, data: %{"type" => ^type} = data} -> {:ok, data}
      _ -> {:error, :expired}
    end
  end

  defp take_challenge(_user_id, _key, _type), do: {:error, :expired}

  defp rebuild_challenge(data, type, extra) do
    rp = relying_party()

    opts =
      [
        origin: rp.origin,
        rp_id: rp.id,
        attestation: "none",
        user_verification: data["user_verification"],
        allowed_cose_algs: @cose_algs,
        timeout: @challenge_seconds,
        bytes: Base.decode64!(data["bytes"])
      ] ++ extra

    challenge =
      case type do
        :attestation -> Wax.new_registration_challenge(opts)
        :authentication -> Wax.new_authentication_challenge(opts)
      end

    %{challenge | issued_at: data["issued_at"]}
  end

  # Library results

  defp wax({:ok, _} = ok), do: ok
  defp wax({:error, _}), do: {:error, :invalid}

  # Values

  defp credential(%Passkey{credential_id: id, public_key: key}) do
    {id, :erlang.binary_to_term(key, [:safe])}
  end

  defp credential_descriptor(%Passkey{credential_id: id}) do
    %{type: "public-key", id: b64(id)}
  end

  defp clean_name(name) when is_binary(name) do
    case name |> String.trim() |> String.slice(0, @max_name_length) do
      "" -> "Passkey"
      name -> name
    end
  end

  defp clean_name(_name), do: "Passkey"

  defp b64(binary), do: Base.url_encode64(binary, padding: false)

  defp decode64(value) when is_binary(value) do
    case Base.url_decode64(value, padding: false) do
      {:ok, binary} -> {:ok, binary}
      :error -> {:error, :invalid}
    end
  end

  defp decode64(_value), do: {:error, :invalid}

  defp unwrap({:ok, result}), do: result
  defp unwrap({:error, _} = error), do: error
end
