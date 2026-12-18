defmodule Keila.Mailings.SenderAdapters.SES do
  use Keila.Mailings.SenderAdapters.Adapter

  @impl true
  def name, do: "ses"

  @impl true
  def schema_fields do
    [
      ses_region: :string,
      ses_access_key: :string,
      ses_secret: :string,
      ses_configuration_set: :string
    ]
  end

  @impl true
  def changeset(changeset, params) do
    changeset
    |> cast(params, [:ses_region, :ses_access_key, :ses_secret, :ses_configuration_set])
    |> validate_required([:ses_region, :ses_access_key, :ses_secret])
  end

  @impl true
  def to_swoosh_config(%{config: config}) do
    [
      adapter: Swoosh.Adapters.AmazonSES,
      region: config.ses_region,
      access_key: config.ses_access_key,
      secret: config.ses_secret
    ]
  end

  @impl true
  def put_provider_options(email, %{config: config}) do
    case config.ses_configuration_set do
      nil ->
        email

      configuration_set ->
        Swoosh.Email.put_provider_option(email, :configuration_set_name, configuration_set)
    end
  end

  @doc """
  Validates the signature of a SNS message
  """
  @spec valid_signature?(map()) :: boolean()
  def valid_signature?(notification) do
    url = notification["SigningCertURL"]
    # Eventletter: version 2 of the signature uses SHA-256, a bad signature is
    # refused instead of raising
    digest = if notification["SignatureVersion"] == "2", do: :sha256, else: :sha
    signature = decode_signature(notification["Signature"])
    key = if is_binary(url) and signature, do: fetch_key(url)

    if key do
      serialized_notification =
        notification
        |> Map.take(~w[Message MessageId SubscribeURL Subject Timestamp Token TopicArn Type])
        |> Enum.sort_by(fn {key, _value} -> key end)
        |> Enum.flat_map(fn {key, value} -> [key, value] end)
        |> Enum.join("\n")
        |> String.replace_suffix("", "\n")

      :public_key.verify(serialized_notification, digest, signature, key)
    else
      false
    end
  end

  # Eventletter: only the certificate of the service itself, on its own address
  defp certificate_url?(%URI{} = uri) do
    uri.scheme == "https" and uri.port == 443 and is_nil(uri.userinfo) and is_nil(uri.query) and
      is_nil(uri.fragment) and
      is_binary(uri.host) and
      Regex.match?(~r/\Asns\.[a-z]{2}(-[a-z]+)+-\d+\.amazonaws\.com\z/, uri.host) and
      is_binary(uri.path) and
      Regex.match?(~r{\A/SimpleNotificationService-[0-9a-zA-Z]+\.pem\z}, uri.path)
  end

  defp decode_signature(value) when is_binary(value) do
    case Base.decode64(value) do
      {:ok, signature} -> signature
      :error -> nil
    end
  end

  defp decode_signature(_), do: nil

  defp fetch_key(url) do
    cached_key = fetch_cached_key(url)

    if cached_key do
      cached_key
    else
      uri = URI.parse(url)

      if certificate_url?(uri) do
        key = download_key(url)
        if key, do: put_cached_key(url, key)
        key
      end
    end
  end

  # Eventletter: a failed download or a file that is not a certificate refuses the
  # notification instead of raising
  defp download_key(url) do
    case Req.get(url, receive_timeout: 5_000, redirect: false, retry: false) do
      {:ok, %{status: 200, body: pem_file}} when is_binary(pem_file) ->
        try do
          extract_key(pem_file)
        rescue
          _ -> nil
        end

      _other ->
        nil
    end
  end

  defp fetch_cached_key(url) do
    if not is_nil(Process.whereis(__MODULE__.Cache)) do
      Agent.get(__MODULE__.Cache, &Map.get(&1, url))
    end
  end

  @doc """
  Put the key from the given URL in an in-memory cache.

  This function is public to allow testing this module.
  """
  @spec put_cached_key(String.t(), :public_key.public_key()) :: :ok
  def put_cached_key(url, key) do
    if is_nil(Process.whereis(__MODULE__.Cache)) do
      Agent.start_link(fn -> %{} end, name: __MODULE__.Cache)
    end

    Agent.update(__MODULE__.Cache, &Map.put(&1, url, key))
  end

  @doc """
  Extract the public key from a PEM file.

  This function is public to allow testing this module.
  """
  @spec extract_key(Path.t()) :: :public_key.public_key()
  def extract_key(pem_file) do
    pem_file
    |> :public_key.pem_decode()
    |> then(fn [{_, cert, _}] -> :public_key.pkix_decode_cert(cert, :otp) end)
    |> fetch_record_field(:OTPTBSCertificate)
    |> fetch_record_field(:OTPSubjectPublicKeyInfo)
    |> fetch_record_field(:RSAPublicKey)
  end

  defp fetch_record_field(record, key) do
    record |> Tuple.to_list() |> Enum.find(fn el -> is_tuple(el) && elem(el, 0) == key end)
  end
end
