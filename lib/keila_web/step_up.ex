defmodule KeilaWeb.StepUp do
  @moduledoc """
  Asks for the password again, and with two-factor sign-in for a code, before
  an action that a taken-over session must not be able to do (ADR 0013).
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend
  alias Keila.{Auth, TwoFactor}

  @window_ms 15 * 60 * 1000
  @limit 10

  @doc "Counts an attempt to enter the password. At most ten per quarter of an hour."
  @spec attempt(Auth.User.id()) :: :ok | {:error, :locked}
  def attempt(user_id) do
    case ExRated.check_rate("step-up:#{user_id}", @window_ms, @limit) do
      {:ok, _count} -> :ok
      {:error, _limit} -> {:error, :locked}
    end
  end

  @doc "The message when `attempt/1` refuses."
  @spec locked_message() :: String.t()
  def locked_message,
    do: dgettext("two_factor", "Too many attempts. Please wait a few minutes.")

  @doc """
  Checks the password in `params["current_password"]` and, with two-factor
  sign-in, the code in `params["code"]`.
  """
  @spec confirm(Auth.User.t(), map() | nil) ::
          :ok | {:error, :current_password | :code, String.t()}
  def confirm(user, params) do
    params = if is_map(params), do: params, else: %{}
    credentials = %{"email" => user.email, "password" => params["current_password"] || ""}

    with :ok <- attempt(user.id),
         {:ok, %Auth.User{id: id}} when id == user.id <-
           Auth.find_user_by_credentials(credentials),
         :ok <- check_code(user, params["code"]) do
      :ok
    else
      {:error, :locked} ->
        {:error, :current_password, locked_message()}

      {:error, :code, message} ->
        {:error, :code, message}

      _ ->
        {:error, :current_password, dgettext("two_factor", "The password is not correct.")}
    end
  end

  defp check_code(user, code) do
    if TwoFactor.code_required?(user.id) do
      case TwoFactor.verify(user.id, code || "") do
        {:ok, _kind} ->
          :ok

        {:error, :locked} ->
          {:error, :code,
           dgettext(
             "two_factor",
             "Too many wrong codes. Please wait %{minutes} minutes before you try again.",
             minutes: TwoFactor.lock_minutes()
           )}

        {:error, _} ->
          {:error, :code, dgettext("two_factor", "The code is not correct or was already used.")}
      end
    else
      :ok
    end
  end

  attr :user, :map, required: true
  attr :error, :string, default: nil

  @doc "The fields that `confirm/2` reads, under `step_up[...]`."
  def fields(assigns) do
    ~H"""
    <div class="flex flex-col">
      <label for="step_up_current_password">
        {dgettext("two_factor", "Current password")}
      </label>
      <input
        type="password"
        id="step_up_current_password"
        name="step_up[current_password]"
        class="text-black"
        autocomplete="current-password"
        required
      />
    </div>
    <div :if={Keila.TwoFactor.code_required?(@user.id)} class="flex flex-col">
      <label for="step_up_code">
        {dgettext("two_factor", "Code from the app or recovery code")}
      </label>
      <input
        type="text"
        id="step_up_code"
        name="step_up[code]"
        class="text-black max-w-xs"
        autocomplete="one-time-code"
        autocapitalize="none"
        autocorrect="off"
        spellcheck="false"
        maxlength="20"
        required
      />
    </div>
    <p :if={@error} class="text-red-400" role="alert">{@error}</p>
    """
  end
end
