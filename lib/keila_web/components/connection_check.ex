defmodule KeilaWeb.ConnectionCheck do
  @moduledoc """
  Button and result of the SMTP connection check in the sender form, see
  `Keila.Mailings.ConnectionCheck`.
  """
  use Phoenix.Component
  use KeilaWeb.Gettext

  @doc "Submit button that checks the connection with the values of the form."
  def button(assigns) do
    ~H"""
    <div class="form-row mt-5">
      <button
        type="submit"
        name="connection_check"
        value="smtp"
        class="button"
        phx-disable-with={dgettext("eventletter", "Checking connection …")}
      >
        {dgettext("eventletter", "Check connection")}
      </button>
      <p class="text-xs text-gray-300">
        {dgettext(
          "eventletter",
          "Connects to the server and signs in with the values above. No email is sent and nothing is saved."
        )}
      </p>
    </div>
    """
  end

  attr :result, :any, required: true

  @doc "Result of the last check."
  def result(assigns) do
    assigns = assign(assigns, ok?: match?({:ok, _}, assigns.result), text: text(assigns.result))

    ~H"""
    <p
      id="connection-check-result"
      role="status"
      tabindex="-1"
      phx-mounted={Phoenix.LiveView.JS.focus()}
      data-result={result_name(@result)}
      class={[
        "max-w-md p-2 rounded text-white",
        if(@ok?, do: "bg-emerald-900", else: "bg-pink-800")
      ]}
    >
      {@text}
    </p>
    """
  end

  defp result_name({_status, name}), do: name

  defp text({:ok, :signed_in}),
    do: dgettext("eventletter", "Connection and sign-in work.")

  defp text({:ok, :connected}),
    do: dgettext("eventletter", "The encrypted connection works. Sign-in was not checked.")

  defp text({:ok, :unencrypted}),
    do:
      dgettext(
        "eventletter",
        "The server can be reached. The connection is not encrypted, so the sign-in was not checked."
      )

  defp text({:error, :rate_limited}),
    do: dgettext("eventletter", "Too many checks. Please wait 15 minutes.")

  defp text({:error, :not_smtp}),
    do: dgettext("eventletter", "Only SMTP senders can be checked.")

  defp text({:error, :invalid}),
    do: dgettext("eventletter", "Please fill in the server and the connection security.")

  defp text({:error, :port}),
    do: dgettext("eventletter", "Only the ports 25, 465, 587 and 2525 can be checked.")

  defp text({:error, :password_required}),
    do:
      dgettext(
        "eventletter",
        "Please enter the password again. The saved password is only used for the saved server, port, user name and connection security."
      )

  defp text({:error, :unreachable}),
    do: dgettext("eventletter", "The server cannot be reached. Check the server and the port.")

  defp text({:error, :timeout}),
    do:
      dgettext("eventletter", "The server did not answer in time. Check the server and the port.")

  defp text({:error, :tls}),
    do:
      dgettext(
        "eventletter",
        "The encryption could not be set up. Check the connection security and the port."
      )

  defp text({:error, :auth}),
    do: dgettext("eventletter", "The server refused the user name or the password.")

  defp text({:error, :no_auth}),
    do:
      dgettext(
        "eventletter",
        "The server does not offer a sign-in on this connection. Check the connection security."
      )

  defp text({:error, _reason}),
    do: dgettext("eventletter", "The check failed. Please try again later.")
end
