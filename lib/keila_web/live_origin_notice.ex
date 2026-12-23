defmodule KeilaWeb.LiveOriginNotice do
  @moduledoc """
  Eventletter: the message shown when the live connection is refused because the
  page was opened at another address. Hidden until `hooks/live-origin.js`
  shows it.
  """

  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  def notice(assigns) do
    assigns = assign(assigns, :url, KeilaWeb.Endpoint.url())

    ~H"""
    <div id="live-origin-notice" class="bg-yellow-200 text-black" role="alert" hidden>
      <p class="container py-5 my-0">
        {dgettext(
          "eventletter",
          "This page was opened at an address that is not set up for this installation, so parts of it do not work, for example the editors and the contact import. Open it at %{url}, or ask your administrator to allow this address with the setting URL_ADDITIONAL_ORIGINS.",
          url: @url
        )}
      </p>
    </div>
    """
  end
end
