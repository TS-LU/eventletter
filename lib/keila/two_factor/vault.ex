defmodule Keila.TwoFactor.Vault do
  @moduledoc """
  Encrypts the authenticator secrets at rest (ADR 0013).

  AES-256-GCM with a random 12-byte nonce. The key is derived from the
  endpoint's `secret_key_base` with a salt that is used for nothing else, so
  a database dump alone does not reveal the secrets. If `SECRET_KEY_BASE`
  changes, stored secrets can no longer be decrypted.

  Format: `<<1, nonce::12 bytes, tag::16 bytes, ciphertext::binary>>`.
  """

  @version 1
  @salt "eventletter two-factor secret v1"
  @aad "eventletter-two-factor"

  @spec encrypt(binary()) :: binary()
  def encrypt(plaintext) when is_binary(plaintext) do
    nonce = :crypto.strong_rand_bytes(12)

    {ciphertext, tag} =
      :crypto.crypto_one_time_aead(:aes_256_gcm, key(), nonce, plaintext, @aad, true)

    <<@version, nonce::binary-size(12), tag::binary-size(16), ciphertext::binary>>
  end

  @spec decrypt(binary()) :: {:ok, binary()} | :error
  def decrypt(<<@version, nonce::binary-size(12), tag::binary-size(16), ciphertext::binary>>) do
    case :crypto.crypto_one_time_aead(:aes_256_gcm, key(), nonce, ciphertext, @aad, tag, false) do
      plaintext when is_binary(plaintext) -> {:ok, plaintext}
      :error -> :error
    end
  end

  def decrypt(_), do: :error

  defp key() do
    :keila
    |> Application.fetch_env!(KeilaWeb.Endpoint)
    |> Keyword.fetch!(:secret_key_base)
    |> Plug.Crypto.KeyGenerator.generate(@salt, length: 32, cache: Plug.Crypto.Keys)
  end
end
