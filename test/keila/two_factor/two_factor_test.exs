defmodule Keila.TwoFactorTest do
  use Keila.DataCase, async: true
  alias Keila.TwoFactor
  alias Keila.TwoFactor.{RecoveryCode, SecondFactor, Vault}

  @now ~U[2026-12-16 10:00:00Z]

  setup do
    user = insert!(:user)
    %{user: user}
  end

  defp code_at(secret, time, offset_steps \\ 0) do
    NimbleTOTP.verification_code(secret, time: DateTime.add(time, offset_steps * 30, :second))
  end

  defp enable(user) do
    {:ok, secret} = TwoFactor.start_setup(user.id)
    {:ok, codes} = TwoFactor.confirm_setup(user.id, code_at(secret, @now), @now)
    {secret, codes}
  end

  describe "setup" do
    test "an unconfirmed secret does not turn the second factor on", %{user: user} do
      {:ok, secret} = TwoFactor.start_setup(user.id)
      assert byte_size(secret) == 20
      refute TwoFactor.enabled?(user.id)
      assert TwoFactor.pending_secret(user.id) == secret
    end

    test "the secret is stored encrypted", %{user: user} do
      {:ok, secret} = TwoFactor.start_setup(user.id)
      factor = Repo.get_by!(SecondFactor, user_id: user.id)
      refute factor.encrypted_secret =~ secret
      assert {:ok, ^secret} = Vault.decrypt(factor.encrypted_secret)
      assert :error = Vault.decrypt(factor.encrypted_secret <> "x")
    end

    test "a valid code turns it on and returns ten recovery codes", %{user: user} do
      {_secret, codes} = enable(user)
      assert TwoFactor.enabled?(user.id)
      assert length(codes) == 10
      assert Enum.all?(codes, &String.match?(&1, ~r/\A[a-z2-9]{5}-[a-z2-9]{5}\z/))
      assert length(Enum.uniq(codes)) == 10
      assert TwoFactor.recovery_codes_left(user.id) == 10

      hashes = Repo.all(RecoveryCode) |> Enum.map(& &1.code_hash)
      refute Enum.any?(hashes, fn hash -> Enum.any?(codes, &String.contains?(hash, &1)) end)
    end

    test "a wrong code keeps it off", %{user: user} do
      {:ok, _secret} = TwoFactor.start_setup(user.id)
      assert {:error, :invalid_code} = TwoFactor.confirm_setup(user.id, "000000", @now)
      refute TwoFactor.enabled?(user.id)
    end

    test "a new setup is refused while it is on", %{user: user} do
      enable(user)
      assert {:error, :already_enabled} = TwoFactor.start_setup(user.id)
    end

    test "the QR code is an SVG and the URI names the issuer", %{user: user} do
      {:ok, secret} = TwoFactor.start_setup(user.id)
      uri = TwoFactor.otpauth_uri(user, secret)
      assert uri =~ "otpauth://totp/Eventletter:"
      assert uri =~ "issuer=Eventletter"
      assert TwoFactor.qr_svg(uri) =~ "<svg"
    end
  end

  describe "verify/3" do
    test "accepts the current code and one step before and after", %{user: user} do
      {secret, _} = enable(user)
      later = DateTime.add(@now, 120, :second)

      assert {:ok, :totp} = TwoFactor.verify(user.id, code_at(secret, later, -1), later)
      assert {:ok, :totp} = TwoFactor.verify(user.id, code_at(secret, later, 1), later)
    end

    test "refuses codes two steps away", %{user: user} do
      {secret, _} = enable(user)
      later = DateTime.add(@now, 300, :second)

      assert {:error, :invalid_code} =
               TwoFactor.verify(user.id, code_at(secret, later, -2), later)

      assert {:error, :invalid_code} = TwoFactor.verify(user.id, code_at(secret, later, 2), later)
    end

    test "a code works only once", %{user: user} do
      {secret, _} = enable(user)
      later = DateTime.add(@now, 120, :second)
      code = code_at(secret, later)

      assert {:ok, :totp} = TwoFactor.verify(user.id, code, later)
      assert {:error, :invalid_code} = TwoFactor.verify(user.id, code, later)
      # An earlier step is refused as well.
      assert {:error, :invalid_code} =
               TwoFactor.verify(user.id, code_at(secret, later, -1), later)
    end

    test "the code used for the setup cannot be used to sign in", %{user: user} do
      {:ok, secret} = TwoFactor.start_setup(user.id)
      code = code_at(secret, @now)
      {:ok, _} = TwoFactor.confirm_setup(user.id, code, @now)
      assert {:error, :invalid_code} = TwoFactor.verify(user.id, code, @now)
    end

    test "accepts spaces in the code", %{user: user} do
      {secret, _} = enable(user)
      later = DateTime.add(@now, 60, :second)
      <<a::binary-size(3), b::binary-size(3)>> = code_at(secret, later)
      assert {:ok, :totp} = TwoFactor.verify(user.id, a <> " " <> b, later)
    end

    test "a recovery code works once, with or without dash and in capitals", %{user: user} do
      {_secret, [first, second | _]} = enable(user)

      assert {:ok, :recovery_code} = TwoFactor.verify(user.id, first, @now)
      assert {:error, :invalid_code} = TwoFactor.verify(user.id, first, @now)

      assert {:ok, :recovery_code} =
               TwoFactor.verify(
                 user.id,
                 second |> String.replace("-", "") |> String.upcase(),
                 @now
               )

      assert TwoFactor.recovery_codes_left(user.id) == 8
    end

    test "returns :not_enabled without a confirmed second factor", %{user: user} do
      assert {:error, :not_enabled} = TwoFactor.verify(user.id, "123456", @now)
      {:ok, _} = TwoFactor.start_setup(user.id)
      assert {:error, :not_enabled} = TwoFactor.verify(user.id, "123456", @now)
    end
  end

  describe "attempt limit" do
    test "five wrong codes lock the code step for 15 minutes", %{user: user} do
      {secret, _} = enable(user)

      for _ <- 1..5 do
        assert {:error, :invalid_code} = TwoFactor.verify(user.id, "000000", @now)
      end

      # Even the right code is refused while locked.
      later = DateTime.add(@now, 60, :second)
      assert {:error, :locked} = TwoFactor.verify(user.id, code_at(secret, later), later)

      after_lock = DateTime.add(@now, 15 * 60 + 30, :second)
      assert {:ok, :totp} = TwoFactor.verify(user.id, code_at(secret, after_lock), after_lock)
      assert Repo.get_by!(SecondFactor, user_id: user.id).failed_attempts == 0
    end

    test "after the lock one more wrong code locks again", %{user: user} do
      enable(user)
      for _ <- 1..5, do: TwoFactor.verify(user.id, "000000", @now)

      after_lock = DateTime.add(@now, 16 * 60, :second)
      assert {:error, :invalid_code} = TwoFactor.verify(user.id, "000000", after_lock)
      assert {:error, :locked} = TwoFactor.verify(user.id, "000000", after_lock)
    end

    test "the counter survives as a database value", %{user: user} do
      enable(user)
      TwoFactor.verify(user.id, "000000", @now)
      TwoFactor.verify(user.id, "abcde-fghjk", @now)
      assert Repo.get_by!(SecondFactor, user_id: user.id).failed_attempts == 2
    end
  end

  describe "recovery codes and turning off" do
    test "new recovery codes replace the old ones", %{user: user} do
      {_secret, [old | _]} = enable(user)
      {:ok, new_codes} = TwoFactor.regenerate_recovery_codes(user.id, @now)
      assert length(new_codes) == 10
      assert {:error, :invalid_code} = TwoFactor.verify(user.id, old, @now)
      assert {:ok, :recovery_code} = TwoFactor.verify(user.id, hd(new_codes), @now)
    end

    test "disable/1 removes the secret and the codes", %{user: user} do
      enable(user)
      :ok = TwoFactor.disable(user.id)
      refute TwoFactor.enabled?(user.id)
      assert Repo.all(RecoveryCode) == []
    end

    test "deleting the user deletes the second factor", %{user: user} do
      enable(user)
      Repo.delete!(user)
      assert Repo.all(SecondFactor) == []
      assert Repo.all(RecoveryCode) == []
    end
  end
end
