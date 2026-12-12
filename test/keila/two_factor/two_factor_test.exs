defmodule Keila.TwoFactorTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo
  import ExUnit.CaptureLog
  alias Keila.{Auth, TwoFactor}
  alias Keila.TwoFactor.{NoticeWorker, RecoveryCode, SecondFactor, Vault}

  # A setup expires after 15 minutes, so the tests use the current time.
  @now DateTime.utc_now() |> DateTime.truncate(:second)

  setup do
    user = insert!(:user)
    %{user: user}
  end

  defp code_at(secret, time, offset_steps \\ 0) do
    NimbleTOTP.verification_code(secret, time: DateTime.add(time, offset_steps * 30, :second))
  end

  defp enable(user) do
    {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
    {:ok, codes} = TwoFactor.confirm_setup(user.id, setup_id, code_at(secret, @now), @now)
    {secret, codes}
  end

  describe "setup" do
    test "an unconfirmed secret does not turn the second factor on", %{user: user} do
      {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
      assert byte_size(secret) == 20
      refute TwoFactor.enabled?(user.id)
      assert TwoFactor.pending_secret(user.id, setup_id) == secret
    end

    test "the secret is stored encrypted", %{user: user} do
      {:ok, %{secret: secret}} = TwoFactor.start_setup(user.id)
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
      {:ok, %{id: setup_id}} = TwoFactor.start_setup(user.id)
      assert {:error, :invalid_code} = TwoFactor.confirm_setup(user.id, setup_id, "000000", @now)
      refute TwoFactor.enabled?(user.id)
    end

    test "a new setup is refused while it is on", %{user: user} do
      enable(user)
      assert {:error, :already_enabled} = TwoFactor.start_setup(user.id)
    end

    test "the QR code is an SVG and the URI names the issuer", %{user: user} do
      {:ok, %{secret: secret}} = TwoFactor.start_setup(user.id)
      uri = TwoFactor.otpauth_uri(user, secret)
      assert uri =~ "otpauth://totp/EventLetter:"
      assert uri =~ "issuer=EventLetter"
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
      {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
      code = code_at(secret, @now)
      {:ok, _} = TwoFactor.confirm_setup(user.id, setup_id, code, @now)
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

  describe "setup binding" do
    test "only the newest setup id can see the secret and confirm", %{user: user} do
      {:ok, %{id: first_id, secret: first}} = TwoFactor.start_setup(user.id)
      # A second session starts its own setup; the first one is replaced.
      {:ok, %{id: second_id, secret: second}} = TwoFactor.start_setup(user.id)

      assert TwoFactor.pending_secret(user.id, first_id) == nil
      assert TwoFactor.pending_secret(user.id, nil) == nil
      assert TwoFactor.pending_secret(user.id, second_id) == second

      assert {:error, :no_setup} =
               TwoFactor.confirm_setup(user.id, first_id, code_at(first, @now), @now)

      assert {:error, :no_setup} =
               TwoFactor.confirm_setup(user.id, nil, code_at(second, @now), @now)

      refute TwoFactor.enabled?(user.id)
      assert {:ok, _} = TwoFactor.confirm_setup(user.id, second_id, code_at(second, @now), @now)
    end

    test "an unfinished setup expires after 15 minutes", %{user: user} do
      {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
      # Counted from the real time: the setup is stamped by the database, and
      # @now is fixed when the file is compiled.
      later = DateTime.add(DateTime.utc_now(), 16 * 60, :second)

      assert TwoFactor.pending_secret(user.id, setup_id, later) == nil

      assert {:error, :no_setup} =
               TwoFactor.confirm_setup(user.id, setup_id, code_at(secret, later), later)

      refute TwoFactor.enabled?(user.id)
    end
  end

  describe "complete_sign_in/3" do
    defp code_step_token(user) do
      {:ok, token} = Auth.create_token(%{scope: "auth.two_factor", user_id: user.id})
      token.key
    end

    test "deletes the token with a valid code", %{user: user} do
      {secret, _} = enable(user)
      key = code_step_token(user)
      later = DateTime.add(@now, 60, :second)

      assert {:ok, user_id, :totp} =
               TwoFactor.complete_sign_in(key, code_at(secret, later), later)

      assert user_id == user.id
      assert Auth.find_token(key, "auth.two_factor") == nil
    end

    test "a used token starts nothing, even with another valid factor", %{user: user} do
      {secret, [recovery | _]} = enable(user)
      key = code_step_token(user)
      later = DateTime.add(@now, 60, :second)

      assert {:ok, _, :totp} = TwoFactor.complete_sign_in(key, code_at(secret, later), later)
      assert {:error, :expired} = TwoFactor.complete_sign_in(key, recovery, later)
      # The recovery code was not used up by the refused request.
      assert TwoFactor.recovery_codes_left(user.id) == 10
      refute_enqueued(worker: NoticeWorker, args: %{"kind" => "recovery_code_used"})
    end

    test "a wrong code keeps the token and counts the attempt", %{user: user} do
      enable(user)
      key = code_step_token(user)

      assert {:error, :invalid_code} = TwoFactor.complete_sign_in(key, "000000", @now)
      assert %Auth.Token{} = Auth.find_token(key, "auth.two_factor")
      assert Repo.get_by!(SecondFactor, user_id: user.id).failed_attempts == 1
    end

    test "a recovery code queues the notice", %{user: user} do
      {_secret, [recovery | _]} = enable(user)
      key = code_step_token(user)

      assert {:ok, _, :recovery_code} = TwoFactor.complete_sign_in(key, recovery, @now)
      assert_enqueued(worker: NoticeWorker, args: %{"kind" => "recovery_code_used"})
    end

    test "the setup at sign-in also needs an unused token", %{user: user} do
      {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
      key = code_step_token(user)
      Auth.find_and_delete_token(key, "auth.two_factor")

      assert {:error, :expired} =
               TwoFactor.complete_required_setup(key, setup_id, code_at(secret, @now), @now)

      refute TwoFactor.enabled?(user.id)

      key = code_step_token(user)

      assert {:ok, user_id, codes} =
               TwoFactor.complete_required_setup(key, setup_id, code_at(secret, @now), @now)

      assert user_id == user.id
      assert length(codes) == 10
      assert Auth.find_token(key, "auth.two_factor") == nil
    end
  end

  describe "unreadable secret" do
    defp make_unreadable(user) do
      Repo.update_all(from(f in SecondFactor, where: f.user_id == ^user.id),
        set: [encrypted_secret: Vault.encrypt(NimbleTOTP.secret()) <> "x"]
      )
    end

    test "can be replaced with a recovery code", %{user: user} do
      {secret, [recovery | _]} = enable(user)
      refute TwoFactor.secret_unreadable?(user.id)

      make_unreadable(user)
      assert TwoFactor.secret_unreadable?(user.id)
      later = DateTime.add(@now, 60, :second)

      # Codes from the app no longer work, and they cannot replace the entry.
      assert {:error, :invalid_code} = TwoFactor.verify(user.id, code_at(secret, later), later)

      assert {:error, :invalid_code} =
               TwoFactor.replace_with_recovery_code(user.id, code_at(secret, later), later)

      assert {:ok, %{id: setup_id, secret: new_secret}} =
               TwoFactor.replace_with_recovery_code(user.id, recovery, later)

      refute TwoFactor.enabled?(user.id)
      assert TwoFactor.recovery_codes_left(user.id) == 0

      assert {:ok, codes} =
               TwoFactor.confirm_setup(user.id, setup_id, code_at(new_secret, later), later)

      assert length(codes) == 10
      assert TwoFactor.enabled?(user.id)
      refute TwoFactor.secret_unreadable?(user.id)
    end
  end

  describe "notice emails" do
    test "are queued in the same transaction as the change", %{user: user} do
      {:ok, %{id: setup_id}} = TwoFactor.start_setup(user.id)
      TwoFactor.confirm_setup(user.id, setup_id, "000000", @now)
      refute_enqueued(worker: NoticeWorker, args: %{"kind" => "enabled"})

      enable(user)
      assert_enqueued(worker: NoticeWorker, args: %{"kind" => "enabled"})
    end

    test "a failed insert is logged" do
      log =
        capture_log(fn ->
          assert {:error, :unavailable} =
                   NoticeWorker.log_result({:error, :unavailable}, "u_1", :locked)
        end)

      assert log =~ "Two-factor notice locked for user u_1 could not be queued"
    end
  end

  describe "replace_with_recovery_code/3" do
    test "replaces a readable entry after a lost phone", %{user: user} do
      {secret, [recovery | _]} = enable(user)
      later = DateTime.add(@now, 60, :second)

      assert {:error, :invalid_code} =
               TwoFactor.replace_with_recovery_code(user.id, code_at(secret, later), later)

      assert {:ok, %{id: _, secret: new_secret}} =
               TwoFactor.replace_with_recovery_code(user.id, recovery, later)

      refute new_secret == secret
      refute TwoFactor.enabled?(user.id)
    end

    test "needs a second factor", %{user: user} do
      assert {:error, :not_enabled} =
               TwoFactor.replace_with_recovery_code(user.id, "abcde-fghjk", @now)
    end
  end
end
