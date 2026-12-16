defmodule KeilaWeb.SendingBanner do
  @moduledoc """
  Bands above every page of signed-in people while sending is held or the
  instance is in maintenance (ADR 0036). Administrators of the instance also see
  who held sending and can release it, or end the maintenance.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend
  use Phoenix.VerifiedRoutes, endpoint: KeilaWeb.Endpoint, router: KeilaWeb.Router

  attr :admin?, :boolean, default: false

  def maintenance(assigns) do
    assigns = assign(assigns, :state, Keila.Operations.Maintenance.state())

    ~H"""
    <section
      :if={@state.enabled}
      class="el-sending-band"
      aria-labelledby="maintenance-title"
      data-maintenance
    >
      <div class="container py-3 flex flex-col sm:flex-row sm:items-center gap-3">
        <div class="flex-grow min-w-0 break-words">
          <p id="maintenance-title" role="status" class="my-0 font-bold">
            {dgettext("eventletter", "Maintenance")}
          </p>
          <p class="my-0">
            {dgettext("eventletter", "Visitors see a maintenance page and nothing is sent.")}
          </p>
        </div>
        <a
          :if={@admin?}
          href={~p"/admin/maintenance"}
          class="el-sending-band__button inline-flex items-center justify-center min-h-[44px] px-4 rounded"
        >
          {dgettext("eventletter", "End maintenance")}
        </a>
      </div>
    </section>
    """
  end

  attr :admin?, :boolean, default: false

  def banner(assigns) do
    assigns = assign(assigns, :state, Keila.Operations.Sending.state())

    ~H"""
    <section
      :if={@state.held}
      class="el-sending-band"
      aria-labelledby="sending-held-title"
      data-sending-held
    >
      <div class="container py-3 flex flex-col sm:flex-row sm:items-center gap-3">
        <div class="flex gap-3 flex-grow min-w-0">
          <svg
            class="h-6 w-6 flex-none"
            viewBox="0 0 24 24"
            fill="currentColor"
            aria-hidden="true"
          >
            <path d="M6 5h4v14H6zM14 5h4v14h-4z" />
          </svg>
          <div class="min-w-0 break-words">
            <p id="sending-held-title" role="status" class="my-0 font-bold">
              {dgettext("eventletter", "Sending is held")}
            </p>
            <p class="my-0">{reason(@state)}</p>
            <p class="my-0 text-sm">
              {dgettext("eventletter", "Since %{time} (UTC)",
                time: Calendar.strftime(@state.since, "%d.%m.%Y %H:%M")
              )}
              <span :if={@admin? && @state.set_by && @state.set_by != "start"}>
                · {dgettext("eventletter", "Held with key %{key}", key: @state.set_by)}
              </span>
            </p>
          </div>
        </div>
        <a
          :if={@admin?}
          href={~p"/admin/sending"}
          class="el-sending-band__button inline-flex items-center justify-center min-h-[44px] px-4 rounded"
        >
          {dgettext("eventletter", "Release sending")}
        </a>
      </div>
    </section>
    """
  end

  defp reason(%{set_by: "start"}),
    do: dgettext("eventletter", "Sending was held when the instance started.")

  defp reason(%{reason: reason}) when reason in [nil, ""],
    do: dgettext("eventletter", "No reason given.")

  defp reason(%{reason: reason}), do: reason
end
