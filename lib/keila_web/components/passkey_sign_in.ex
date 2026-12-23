defmodule KeilaWeb.PasskeySignIn do
  @moduledoc """
  The parts of Keila's sign-in pages that belong to signing in with a passkey
  alone (ADR 0039).

  `button/1` is "Sign in with a passkey" below the password form. It is rendered
  only if a passkey of the instance may sign in alone, and it stays hidden
  until the script finds that the browser supports passkeys. The checkbox
  "Stay signed in on this device" of the form applies to it too.

  `review/1` lists, after a password reset, the passkeys that still sign in
  without the password, each with a button that removes it.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend
  alias Keila.TwoFactor.Passkeys
  alias KeilaWeb.Router.Helpers, as: Routes

  @review_key :passkey_review

  @doc """
  Prepares the page after a password reset of this user: the passkeys to show
  and, if there are any, the permission of this browser to remove them.
  """
  @spec start_review(Plug.Conn.t(), Keila.Auth.User.id()) :: Plug.Conn.t()
  def start_review(conn, user_id) do
    case Passkeys.sign_in_passkeys(user_id) do
      [] ->
        conn
        |> Plug.Conn.delete_session(@review_key)
        |> Plug.Conn.assign(:review_passkeys, [])

      passkeys ->
        conn
        |> Plug.Conn.put_session(@review_key, Passkeys.start_review(user_id))
        |> Plug.Conn.assign(:review_passkeys, passkeys)
    end
  end

  @doc "The user whose passkeys this browser may remove, or `nil`."
  @spec review_user(Plug.Conn.t()) :: Keila.Auth.User.id() | nil
  def review_user(conn), do: Passkeys.review_user(Plug.Conn.get_session(conn, @review_key))

  attr :conn, :any, required: true
  attr :passkeys, :list, required: true
  attr :notice, :string, default: nil

  def review(assigns) do
    ~H"""
    <p :if={@notice} class="text-lg text-gray-200" role="status" data-test="passkey-review-notice">
      {@notice}
    </p>
    <section
      :if={@passkeys != []}
      class="flex flex-col gap-3 text-left"
      aria-labelledby="passkey-review-title"
      data-test="passkey-review"
    >
      <h2 id="passkey-review-title" class="text-xl font-bold">
        {dgettext("passkeys", "Passkeys that sign in without your password")}
      </h2>
      <p class="text-gray-200">
        {dgettext(
          "passkeys",
          "A new password does not remove them. Remove every passkey that you do not recognise."
        )}
      </p>
      <ul class="flex flex-col gap-2">
        <li
          :for={passkey <- @passkeys}
          class="flex flex-wrap items-center gap-3 bg-gray-800 rounded p-3"
        >
          <div class="flex-1 min-w-[12rem]">
            <p class="font-bold break-words">{passkey.name}</p>
            <p class="text-sm text-gray-300">
              {dgettext("passkeys", "Added %{date}", date: day(passkey.inserted_at))}
              <%= if passkey.last_used_at do %>
                · {dgettext("passkeys", "Last used %{date}", date: day(passkey.last_used_at))}
              <% end %>
            </p>
          </div>
          <.form for={%{}} action={Routes.passkey_sign_in_path(@conn, :remove, passkey.id)}>
            <button class="button button--warn min-h-[2.75rem]" data-test="passkey-review-remove">
              {dgettext("passkeys", "Remove")}
              <span class="sr-only">{passkey.name}</span>
            </button>
          </.form>
        </li>
      </ul>
    </section>
    """
  end

  defp day(datetime), do: Calendar.strftime(datetime, "%Y-%m-%d")

  attr :conn, :any, required: true

  def button(assigns) do
    assigns = assign(assigns, :available?, Keila.TwoFactor.Passkeys.sign_in_available?())

    ~H"""
    <div
      :if={@available?}
      data-passkey="sign-in"
      data-test="passkey-sign-in"
      data-options-url={Routes.passkey_sign_in_path(@conn, :options)}
      data-submit-url={Routes.passkey_sign_in_path(@conn, :create)}
      data-csrf={Plug.CSRFProtection.get_csrf_token()}
      data-msg-cancelled={
        dgettext(
          "passkeys",
          "The passkey was not confirmed. Try again or sign in with your password."
        )
      }
      data-msg-invalid={
        dgettext("passkeys", "You cannot sign in here with this passkey. Use your password.")
      }
      data-msg-second-step-only={
        dgettext(
          "passkeys",
          "This passkey only works as a second step. Sign in with your password."
        )
      }
      data-msg-locked={dgettext("passkeys", "Too many wrong tries. Wait a few minutes.")}
      data-msg-generic={
        dgettext(
          "passkeys",
          "Something went wrong. Reload the page or sign in with your password."
        )
      }
      hidden
    >
      <div class="auth-passkey">
        <p class="auth-passkey__or">{dgettext("passkeys", "or")}</p>
        <button type="button" class="button button--large auth-passkey__button" data-passkey-start>
          {dgettext("passkeys", "Sign in with a passkey")}
        </button>
        <p class="text-red-300" role="alert" data-passkey-message hidden></p>
      </div>
      <script defer src={Routes.static_path(@conn, "/js/passkey.js")}>
      </script>
    </div>
    """
  end
end
