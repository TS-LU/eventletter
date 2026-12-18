defmodule Keila.Mailings.ConnectionCheck do
  @moduledoc """
  Checks that an SMTP sender can reach its mail server, set up encryption and
  sign in, without sending an email.

  The check takes the values of the sender form, saved or not. Results are
  categories only: the answer of the mail server is never shown, and the
  password is never logged.

  Rules:

  - Only senders of the type `smtp`. Shared senders are not checked.
  - Only the ports 25, 465, 587 and 2525.
  - The stored password is used only when server, port, user name and
    connection security are unchanged. Otherwise the password has to be
    entered again, so a stored password is never sent to another server.
  - Without encryption there is no sign-in: the check only connects.
  - 10 checks per user in 15 minutes, 10 seconds per check.
  """

  require Logger
  import Ecto.Changeset, only: [get_field: 2]

  alias Keila.Mailings.Sender
  alias Keila.Mailings.SenderAdapters.SMTP

  @ports [25, 465, 587, 2525]
  @limit 10
  @window 15 * 60 * 1000
  @default_timeout 10_000
  @stored_password_keys [:smtp_relay, :smtp_port, :smtp_username, :smtp_tls_mode]

  @type error ::
          :rate_limited
          | :not_smtp
          | :invalid
          | :port
          | :password_required
          | :unreachable
          | :timeout
          | :tls
          | :auth
          | :no_auth
          | :failed
  @type result :: {:ok, :signed_in | :connected | :unencrypted} | {:error, error()}

  @doc "Ports a check may connect to."
  @spec ports() :: [pos_integer()]
  def ports, do: @ports

  @doc """
  Checks the connection with the sender `params` of the form. `sender` is the
  saved sender or `nil` for a new one.
  """
  @spec check(Sender.t() | nil, term(), map(), term()) :: result()
  def check(sender, project_id, params, user_id) do
    result =
      with :ok <- within_limit(user_id),
           {:ok, config} <- form_config(sender, project_id, params),
           :ok <- check_port(config) do
        connect(config)
      end

    Logger.info(
      "Sender connection check by user #{user_id} in project #{project_id}: " <>
        "host #{inspect(host(sender, params))}, result #{inspect(result)}"
    )

    result
  end

  defp within_limit(user_id) do
    case ExRated.check_rate("sender-connection-check:#{user_id}", @window, @limit) do
      {:ok, _count} -> :ok
      {:error, _limit} -> {:error, :rate_limited}
    end
  end

  defp form_config(sender, project_id, params) do
    config_params = Map.get(params, "config") || %{}
    password = Map.get(config_params, "smtp_password")
    config_params = Map.delete(config_params, "smtp_password")

    # The form sends the id of the saved configuration; without it the
    # configuration could not be changed.
    config_params =
      if sender && sender.config,
        do: Map.put(config_params, "id", sender.config.id),
        else: config_params

    params = Map.put(params, "config", config_params)

    changeset =
      if sender,
        do: Sender.update_changeset(sender, params),
        else: Sender.creation_changeset(%Sender{}, Map.put(params, "project_id", project_id))

    config = get_field(changeset, :config)

    cond do
      is_nil(config) or config.type != "smtp" or
          (sender && not is_nil(sender.shared_sender_id)) ->
        {:error, :not_smtp}

      blank?(config.smtp_relay) or config.smtp_tls_mode not in ["tls", "starttls", "none"] ->
        {:error, :invalid}

      config.smtp_tls_mode == "none" ->
        {:ok, %{config | smtp_auth_method: "none", smtp_password: nil}}

      config.smtp_auth_method == "none" ->
        {:ok, %{config | smtp_password: nil}}

      not blank?(password) ->
        {:ok, %{config | smtp_password: password}}

      stored_password_usable?(sender, config) ->
        {:ok, %{config | smtp_password: sender.config.smtp_password}}

      true ->
        {:error, :password_required}
    end
  end

  defp stored_password_usable?(%Sender{config: %{smtp_password: stored} = saved}, config)
       when is_binary(stored) and stored != "" do
    Enum.all?(@stored_password_keys, &(Map.get(saved, &1) == Map.get(config, &1)))
  end

  defp stored_password_usable?(_sender, _config), do: false

  defp check_port(%{smtp_port: port}) when port in @ports, do: :ok
  defp check_port(_config), do: {:error, :port}

  defp connect(config) do
    timeout = Application.get_env(:keila, __MODULE__, [])[:timeout] || @default_timeout
    encrypted? = config.smtp_tls_mode != "none"

    options =
      %{config: config}
      |> SMTP.to_swoosh_config()
      |> Enum.reject(fn {key, value} -> is_nil(value) or key == :adapter end)
      |> Swoosh.Adapters.SMTP.gen_smtp_config()
      |> Keyword.merge(retries: 0, timeout: timeout)
      |> then(&if(encrypted?, do: &1, else: Keyword.put(&1, :auth, :never)))

    task = Task.async(fn -> open(options) end)

    case Task.yield(task, timeout + 2_000) || Task.shutdown(task, :brutal_kill) do
      {:ok, :ok} -> {:ok, classify_success(config)}
      {:ok, {:error, reason}} -> {:error, reason}
      _ -> {:error, :timeout}
    end
  end

  @doc false
  def classify_success(%{smtp_tls_mode: "none"}), do: :unencrypted
  def classify_success(%{smtp_auth_method: "password"}), do: :signed_in
  def classify_success(_config), do: :connected

  defp open(options) do
    case :gen_smtp_client.open(options) do
      {:ok, socket} ->
        :gen_smtp_client.close(socket)
        :ok

      {:error, :bad_option, _reason} ->
        {:error, :invalid}

      {:error, _type, reason} ->
        {:error, classify(reason)}

      _other ->
        {:error, :failed}
    end
  rescue
    _exception -> {:error, :failed}
  catch
    _kind, _reason -> {:error, :failed}
  end

  @doc false
  @spec classify(term()) :: error()
  def classify({:permanent_failure, _host, :auth_failed}), do: :auth
  def classify({:missing_requirement, _host, :auth}), do: :no_auth
  def classify({:missing_requirement, _host, :tls}), do: :tls
  def classify({:temporary_failure, _host, :tls_failed}), do: :tls
  def classify({:network_failure, _host, {:error, :timeout}}), do: :timeout
  def classify({:network_failure, _host, {:error, _reason}}), do: :unreachable
  def classify(_reason), do: :failed

  defp host(sender, params) do
    get_in(params, ["config", "smtp_relay"]) || (sender && sender.config.smtp_relay)
  end

  defp blank?(value), do: is_nil(value) or String.trim(to_string(value)) == ""
end
