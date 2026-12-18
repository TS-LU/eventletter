defmodule Keila.TwoFactor.PasskeysTest do
  use Keila.DataCase, async: false
  alias Keila.PasskeyHelper, as: Helper
  alias Keila.TwoFactor
  alias Keila.TwoFactor.{Passkey, Passkeys, SecondFactor}

  # Read at run time: a compile time value expires in a slow run.
  defp now, do: DateTime.utc_now(:second)

  setup do
    user = insert!(:user)
    {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
    code = NimbleTOTP.verification_code(secret, time: now())
    {:ok, _codes} = TwoFactor.confirm_setup(user.id, setup_id, code, now())
    %{user: user, device: Helper.authenticator()}
  end

  defp register(user, device, answer_opts \\ []) do
    {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)

    Passkeys.register(
      user.id,
      key,
      Helper.attestation(device, options, answer_opts),
      "Phone"
    )
  end

  defp challenge(user) do
    {:ok, %{key: key, options: options}} = Passkeys.authentication_options(user.id)
    {key, options}
  end

  defp sign_in(user, device, answer_opts \\ [], now \\ now()) do
    {key, options} = challenge(user)
    Passkeys.verify(user.id, key, Helper.assertion(device, options, answer_opts), now)
  end

  describe "registration" do
    test "a passkey is saved with its public key and name", %{user: user, device: device} do
      assert {:ok, %Passkey{} = passkey} = register(user, device)
      assert passkey.name == "Phone"
      assert passkey.credential_id == device.credential_id
      assert passkey.sign_count == 0
      assert [%Passkey{id: id}] = Passkeys.list(user.id)
      assert id == passkey.id
    end

    test "the options ask for no attestation and list existing passkeys", %{
      user: user,
      device: device
    } do
      {:ok, _} = register(user, device)
      {:ok, %{options: options}} = Passkeys.registration_options(user)
      assert options.attestation == "none"
      assert options.rp.id == Passkeys.relying_party().id
      assert Enum.map(options.pubKeyCredParams, & &1.alg) == [-7, -257]
      assert [%{type: "public-key"}] = options.excludeCredentials
    end

    test "needs a confirmed second factor" do
      other = insert!(:user)
      assert {:error, :not_enabled} = Passkeys.registration_options(other)
    end

    test "a challenge works once", %{user: user, device: device} do
      {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)
      answer = Helper.attestation(device, options)
      assert {:ok, _} = Passkeys.register(user.id, key, answer, "A")
      assert {:error, :expired} = Passkeys.register(user.id, key, answer, "A")
    end

    test "a failed check uses up the challenge", %{user: user, device: device} do
      {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)

      wrong =
        Helper.attestation(device, options, challenge: Base.url_encode64("other", padding: false))

      assert {:error, :invalid} = Passkeys.register(user.id, key, wrong, "A")

      assert {:error, :expired} =
               Passkeys.register(user.id, key, Helper.attestation(device, options), "A")
    end

    test "a new request replaces the open challenge", %{user: user, device: device} do
      {:ok, %{key: first, options: old}} = Passkeys.registration_options(user)
      {:ok, %{key: second, options: new}} = Passkeys.registration_options(user)

      assert {:error, :expired} =
               Passkeys.register(user.id, first, Helper.attestation(device, old), "A")

      assert {:ok, _} = Passkeys.register(user.id, second, Helper.attestation(device, new), "A")
    end

    test "a challenge of another user is refused", %{user: user, device: device} do
      other = insert!(:user)
      {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)
      answer = Helper.attestation(device, options)
      assert {:error, :expired} = Passkeys.register(other.id, key, answer, "A")
    end

    test "an old challenge is refused", %{user: user, device: device} do
      {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)

      Repo.update_all(Keila.Auth.Token,
        set: [expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
      )

      assert {:error, :expired} =
               Passkeys.register(user.id, key, Helper.attestation(device, options), "A")
    end

    test "a challenge that is too old for the library is refused", %{user: user, device: device} do
      {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)

      Repo.update_all(Keila.Auth.Token,
        set: [
          data: %{
            "type" => "attestation",
            "bytes" => Base.encode64(Base.url_decode64!(options.challenge, padding: false)),
            "issued_at" => System.system_time(:second) - 600,
            "user_verification" => "preferred"
          }
        ]
      )

      assert {:error, :invalid} =
               Passkeys.register(user.id, key, Helper.attestation(device, options), "A")
    end

    test "a wrong challenge in the client data is refused", %{user: user, device: device} do
      {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)

      answer =
        Helper.attestation(device, options, challenge: Base.url_encode64("other", padding: false))

      assert {:error, :invalid} = Passkeys.register(user.id, key, answer, "A")
      assert Passkeys.list(user.id) == []
    end

    test "a wrong origin is refused", %{user: user, device: device} do
      assert {:error, :invalid} = register(user, device, origin: "https://evil.example")
    end

    test "a wrong relying party id is refused", %{user: user, device: device} do
      assert {:error, :invalid} = register(user, device, rp_id: "evil.example")
    end

    test "the same passkey cannot be added twice", %{user: user, device: device} do
      assert {:ok, _} = register(user, device)
      assert {:error, :already_registered} = register(user, device)
    end

    test "the number of passkeys is limited", %{user: user} do
      for _ <- 1..Passkeys.max_passkeys(), do: {:ok, _} = register(user, Helper.authenticator())
      assert {:error, :too_many} = Passkeys.registration_options(user)
    end

    test "an empty name becomes Passkey", %{user: user, device: device} do
      {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)
      {:ok, passkey} = Passkeys.register(user.id, key, Helper.attestation(device, options), "  ")
      assert passkey.name == "Passkey"
    end

    test "garbage input is refused", %{user: user} do
      {:ok, %{key: key}} = Passkeys.registration_options(user)

      assert {:error, :invalid} =
               Passkeys.register(user.id, key, %{"attestationObject" => "!!"}, "A")
    end
  end

  describe "sign-in" do
    setup %{user: user, device: device} do
      {:ok, _} = register(user, device)
      :ok
    end

    test "a correct assertion works and sets the last use", %{user: user, device: device} do
      assert {:ok, %Passkey{last_used_at: %DateTime{}}} = sign_in(user, device)
    end

    test "a wrong signature is refused and counts as a wrong try", %{user: user, device: device} do
      assert {:error, :invalid_passkey} = sign_in(user, device, bad_signature: true)
      assert %SecondFactor{failed_attempts: 1} = Repo.get_by!(SecondFactor, user_id: user.id)
    end

    test "a passkey of another device is refused", %{user: user} do
      assert {:error, :invalid_passkey} = sign_in(user, Helper.authenticator())
    end

    test "a challenge works once, also after a failure", %{user: user, device: device} do
      {key, options} = challenge(user)
      answer = Helper.assertion(device, options)
      assert {:ok, _} = Passkeys.verify(user.id, key, answer, now())
      assert {:error, :expired} = Passkeys.verify(user.id, key, answer, now())

      {key, options} = challenge(user)
      bad = Helper.assertion(device, options, bad_signature: true)
      assert {:error, :invalid_passkey} = Passkeys.verify(user.id, key, bad, now())

      assert {:error, :expired} =
               Passkeys.verify(user.id, key, Helper.assertion(device, options), now())
    end

    test "a wrong origin is refused", %{user: user, device: device} do
      assert {:error, :invalid_passkey} = sign_in(user, device, origin: "https://evil.example")
    end

    test "a wrong relying party id is refused", %{user: user, device: device} do
      assert {:error, :invalid_passkey} = sign_in(user, device, rp_id: "evil.example")
    end

    test "a wrong challenge is refused", %{user: user, device: device} do
      assert {:error, :invalid_passkey} =
               sign_in(user, device, challenge: Base.url_encode64("other", padding: false))
    end

    test "the sign count must grow", %{user: user, device: device} do
      assert {:ok, %{sign_count: 5}} = sign_in(user, device, sign_count: 5)
      assert {:error, :invalid_passkey} = sign_in(user, device, sign_count: 5)
      assert {:error, :invalid_passkey} = sign_in(user, device, sign_count: 3)
      assert {:ok, %{sign_count: 6}} = sign_in(user, device, sign_count: 6)
    end

    test "a counter that stays at zero is fine (synchronised passkeys)", %{
      user: user,
      device: device
    } do
      assert {:ok, _} = sign_in(user, device, sign_count: 0)
      assert {:ok, _} = sign_in(user, device, sign_count: 0)
    end

    test "without user verification it works in the optional mode", %{user: user, device: device} do
      assert {:ok, _} = sign_in(user, device, uv: false)
    end

    test "without user verification it is refused in the required mode", %{
      user: user,
      device: device
    } do
      with_mode(:required, fn ->
        {key, options} = challenge(user)
        assert options.userVerification == "required"
        answer = Helper.assertion(device, options, uv: false)
        assert {:error, :invalid_passkey} = Passkeys.verify(user.id, key, answer, now())

        assert {:ok, _} = sign_in(user, device, uv: true)
      end)
    end

    test "five wrong tries lock the step, also for a correct passkey", %{
      user: user,
      device: device
    } do
      for _ <- 1..TwoFactor.max_failed_attempts() do
        assert {:error, :invalid_passkey} = sign_in(user, device, bad_signature: true)
      end

      assert {:error, :locked} = sign_in(user, device)
      later = DateTime.add(now(), (TwoFactor.lock_minutes() + 1) * 60, :second)
      assert {:ok, _} = sign_in(user, device, [], later)
    end

    test "a correct passkey resets the counter of wrong tries", %{user: user, device: device} do
      assert {:error, :invalid_passkey} = sign_in(user, device, bad_signature: true)
      assert {:ok, _} = sign_in(user, device)
      assert %SecondFactor{failed_attempts: 0} = Repo.get_by!(SecondFactor, user_id: user.id)
    end

    test "garbage input is refused", %{user: user} do
      {key, _options} = challenge(user)
      assert {:error, :invalid_passkey} = Passkeys.verify(user.id, key, %{"id" => 1}, now())
    end
  end

  describe "sign-in token" do
    setup %{user: user, device: device} do
      {:ok, _} = register(user, device)

      {:ok, token} =
        Keila.Auth.create_token(%{
          scope: "auth.two_factor",
          user_id: user.id,
          expires_at: DateTime.add(now(), 300, :second)
        })

      %{token: token}
    end

    test "completes the step and deletes the token", %{user: user, device: device, token: token} do
      {key, options} = challenge(user)
      answer = Helper.assertion(device, options)
      user_id = user.id
      assert {:ok, ^user_id, :passkey} = Passkeys.complete_sign_in(token.key, key, answer, now())
      assert nil == Keila.Auth.find_token(token.key, "auth.two_factor")
    end

    test "keeps the token after a wrong passkey", %{user: user, device: device, token: token} do
      {key, options} = challenge(user)
      answer = Helper.assertion(device, options, bad_signature: true)
      assert {:error, :invalid_passkey} = Passkeys.complete_sign_in(token.key, key, answer, now())
      assert Keila.Auth.find_token(token.key, "auth.two_factor")
    end

    test "an unknown token ends the step", %{user: user, device: device} do
      {key, options} = challenge(user)
      answer = Helper.assertion(device, options)
      assert {:error, :expired} = Passkeys.complete_sign_in("nope", key, answer, now())
    end
  end

  describe "management" do
    test "a user deletes only their own passkey", %{user: user, device: device} do
      {:ok, passkey} = register(user, device)
      other = insert!(:user)
      assert {:error, :not_found} = Passkeys.delete(other.id, passkey.id)
      assert :ok = Passkeys.delete(user.id, passkey.id)
      assert Passkeys.count(user.id) == 0
    end

    test "turning the second factor off removes the passkeys", %{user: user, device: device} do
      {:ok, _} = register(user, device)
      TwoFactor.disable(user.id)
      assert Passkeys.count(user.id) == 0
    end

    test "replacing the entry with a recovery code removes the passkeys", %{
      user: user,
      device: device
    } do
      {:ok, _} = register(user, device)
      {:ok, [code | _]} = TwoFactor.regenerate_recovery_codes(user.id)
      assert {:ok, _} = TwoFactor.replace_with_recovery_code(user.id, code)
      assert Passkeys.count(user.id) == 0
    end

    test "the reset by the operator removes the passkeys", %{user: user, device: device} do
      {:ok, _} = register(user, device)
      assert :ok = TwoFactor.reset_by_operator(user.id)
      assert Passkeys.count(user.id) == 0
    end

    test "no passkeys means no options", %{user: user} do
      assert {:error, :no_passkeys} = Passkeys.authentication_options(user.id)
    end
  end

  defp with_mode(mode, fun) do
    key = Keila.TwoFactor
    old = Application.get_env(:keila, key, [])
    Application.put_env(:keila, key, Keyword.put(old, :mode, mode))

    try do
      fun.()
    after
      Application.put_env(:keila, key, old)
    end
  end
end
