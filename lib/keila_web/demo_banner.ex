defmodule KeilaWeb.DemoBanner do
  @moduledoc "Banner of the demo instance with the time of the next reset (ADR 0021)."
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  attr :signed_in?, :boolean, default: false

  def banner(assigns) do
    assigns =
      assigns
      |> assign(:next_reset, Keila.Demo.next_reset())
      |> assign(:login, Keila.Demo.login())

    ~H"""
    <div class="bg-sky-200 text-black" role="status" data-demo-banner>
      <p class="container py-3 my-0">
        <strong>{dgettext("eventletter", "Demo")}</strong>
        {dgettext(
          "eventletter",
          "Everything here is invented, and no email is sent. The data is reset at %{time} (UTC).",
          time: Calendar.strftime(@next_reset, "%H:%M")
        )}
        <span :if={@login && !@signed_in?}>
          {dgettext("eventletter", "Sign in with %{email} and the password %{password}.",
            email: elem(@login, 0),
            password: elem(@login, 1)
          )}
        </span>
      </p>
    </div>
    """
  end
end
