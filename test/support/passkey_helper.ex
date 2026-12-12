defmodule Keila.PasskeyHelper do
  @moduledoc """
  Builds the answers of a browser for passkey tests (ADR 0014): attestation
  and assertion with an ES256 key, as a platform authenticator sends them. No
  browser is needed.
  """

  import Bitwise

  @up 0x01
  @uv 0x04
  @at 0x40

  @doc "A new authenticator: a key pair and a credential id."
  def authenticator() do
    {public, private} = :crypto.generate_key(:ecdh, :secp256r1)
    <<4, x::binary-size(32), y::binary-size(32)>> = public

    %{
      private: private,
      credential_id: :crypto.strong_rand_bytes(32),
      cose_key: %{1 => 2, 3 => -7, -1 => 1, -2 => x, -3 => y}
    }
  end

  @doc """
  The answer to `navigator.credentials.create`. Options: `:uv` (default
  true), `:origin`, `:rp_id`, `:sign_count`, `:challenge` (bytes sent in the
  client data, default the challenge of the options).
  """
  def attestation(authenticator, options, opts \\ []) do
    rp_id = Keyword.get(opts, :rp_id, Keila.TwoFactor.Passkeys.relying_party().id)
    credential = authenticator.credential_id
    cose = cbor(authenticator.cose_key)

    auth_data =
      auth_data(rp_id, flags(opts) ||| @at, Keyword.get(opts, :sign_count, 0)) <>
        <<0::128, byte_size(credential)::16>> <> credential <> cose

    object =
      CBOR.encode(%{
        "fmt" => "none",
        "attStmt" => %{},
        "authData" => %CBOR.Tag{tag: :bytes, value: auth_data}
      })

    %{
      "id" => b64(credential),
      "attestationObject" => b64(object),
      "clientDataJSON" => b64(client_data("webauthn.create", options, opts))
    }
  end

  @doc """
  The answer to `navigator.credentials.get`. Same options as
  `attestation/3`, and `:bad_signature`.
  """
  def assertion(authenticator, options, opts \\ []) do
    rp_id = Keyword.get(opts, :rp_id, Keila.TwoFactor.Passkeys.relying_party().id)
    auth_data = auth_data(rp_id, flags(opts), Keyword.get(opts, :sign_count, 0))
    client_data = client_data("webauthn.get", options, opts)
    signed = auth_data <> :crypto.hash(:sha256, client_data)

    signature =
      :crypto.sign(:ecdsa, :sha256, signed, [authenticator.private, :secp256r1])

    signature =
      if opts[:bad_signature], do: flip_last_byte(signature), else: signature

    %{
      "id" => b64(authenticator.credential_id),
      "authenticatorData" => b64(auth_data),
      "clientDataJSON" => b64(client_data),
      "signature" => b64(signature)
    }
  end

  defp flags(opts) do
    base = @up
    if Keyword.get(opts, :uv, true), do: base ||| @uv, else: base
  end

  defp auth_data(rp_id, flags, sign_count) do
    :crypto.hash(:sha256, rp_id) <> <<flags, sign_count::32>>
  end

  defp client_data(type, options, opts) do
    challenge = Keyword.get(opts, :challenge, options.challenge)

    Jason.encode!(%{
      type: type,
      challenge: challenge,
      origin: Keyword.get(opts, :origin, rp_origin())
    })
  end

  defp rp_origin(), do: Keila.TwoFactor.Passkeys.relying_party().origin

  defp flip_last_byte(binary) do
    size = byte_size(binary) - 1
    <<head::binary-size(^size), last>> = binary
    head <> <<Bitwise.bxor(last, 1)>>
  end

  defp cbor(map) do
    map
    |> Map.new(fn
      {k, v} when is_binary(v) -> {k, %CBOR.Tag{tag: :bytes, value: v}}
      other -> other
    end)
    |> CBOR.encode()
  end

  defp b64(binary), do: Base.url_encode64(binary, padding: false)
end
