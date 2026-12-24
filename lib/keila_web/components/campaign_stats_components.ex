defmodule KeilaWeb.CampaignStatsComponents do
  @moduledoc """
  Statistics over several campaigns (ADR 0016): sums with rates, one row per
  campaign and the open and click rates per month. Only numbers, never
  people.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias KeilaWeb.Router.Helpers, as: Routes

  attr :summary, :map, required: true

  def summary(assigns) do
    ~H"""
    <div id="campaign-stats-summary">
      <dl class="grid grid-cols-2 md:grid-cols-4 gap-4">
        <.figure
          key="sent"
          label={dgettext("eventletter", "Sent")}
          value={@summary.sums.sent}
          detail={
            dngettext("eventletter", "%{count} campaign", "%{count} campaigns", @summary.campaigns)
          }
        />
        <.figure
          key="opened"
          label={dgettext("eventletter", "Opened")}
          value={@summary.sums.opened}
          detail={percent(@summary.rates.opened)}
        />
        <.figure
          key="clicked"
          label={dgettext("eventletter", "Clicked")}
          value={@summary.sums.clicked}
          detail={percent(@summary.rates.clicked)}
        />
        <.figure
          key="unsubscribed"
          label={dgettext("eventletter", "Unsubscribed")}
          value={@summary.sums.unsubscribed}
          detail={percent(@summary.rates.unsubscribed)}
        />
        <.figure
          key="failed"
          label={dgettext("eventletter", "Failed")}
          value={@summary.sums.failed}
          detail={percent(@summary.rates.failed)}
        />
        <%= if @summary.bounces_recorded? do %>
          <.figure
            key="hard_bounces"
            label={dgettext("eventletter", "Hard bounces")}
            value={@summary.sums.hard_bounces}
            detail={percent(@summary.rates.hard_bounces)}
          />
          <%= if @summary.complaints_recorded? do %>
            <.figure
              key="complaints"
              label={dgettext("eventletter", "Complaints")}
              value={@summary.sums.complaints}
              detail={percent(@summary.rates.complaints)}
            />
          <% end %>
        <% else %>
          <.figure
            key="hard_bounces"
            label={dgettext("eventletter", "Hard bounces and complaints")}
            value={dgettext("eventletter", "Not available")}
            detail={dgettext("eventletter", "SMTP senders do not report them")}
          />
        <% end %>
      </dl>
      <p class="text-sm text-gray-400 mt-4 max-w-3xl">
        {dgettext(
          "eventletter",
          "Rates are based on the sent emails. Opens are not reliable: some email apps load images in advance, others block them. Clicks are more reliable."
        )}
        <%= if @summary.untracked_campaigns > 0 do %>
          {dngettext(
            "eventletter",
            "%{count} campaign does not track opens and clicks and is left out of these rates.",
            "%{count} campaigns do not track opens and clicks and are left out of these rates.",
            @summary.untracked_campaigns
          )}
        <% end %>
      </p>
    </div>
    """
  end

  attr :key, :string, required: true
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :detail, :string, default: nil

  defp figure(assigns) do
    ~H"""
    <div class="bg-gray-800 p-4" data-figure={@key}>
      <dt class="text-sm text-gray-400">{@label}</dt>
      <dd class="text-2xl text-gray-100">{@value}</dd>
      <dd :if={@detail} class="text-sm text-gray-300">{@detail}</dd>
    </div>
    """
  end

  attr :rows, :list, required: true
  attr :conn, :map, required: true
  attr :project_id, :string, required: true

  def table(assigns) do
    ~H"""
    <div class="overflow-x-auto">
      <table class="w-full text-left" id="campaign-stats-table">
        <thead>
          <tr class="text-sm text-gray-400">
            <th class="p-2">{dgettext("eventletter", "Campaign")}</th>
            <th class="p-2">{dgettext("eventletter", "Sent on")}</th>
            <th class="p-2 text-right">{dgettext("eventletter", "Sent")}</th>
            <th class="p-2 text-right">{dgettext("eventletter", "Opened")}</th>
            <th class="p-2 text-right">{dgettext("eventletter", "Clicked")}</th>
            <th class="p-2 text-right">{dgettext("eventletter", "Unsubscribed")}</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={row <- @rows} class="border-t border-gray-700">
            <td class="p-2">
              <a
                href={Routes.campaign_path(@conn, :stats, @project_id, row.campaign.id)}
                class="hover:underline"
              >
                {row.campaign.subject}
              </a>
            </td>
            <td class="p-2 whitespace-nowrap">
              {Calendar.strftime(row.campaign.sent_at, "%d.%m.%Y")}
            </td>
            <td class="p-2 text-right">{row.sent}</td>
            <td class="p-2 text-right">
              {if row.tracked?, do: row.opened, else: "–"}
            </td>
            <td class="p-2 text-right">
              {if row.tracked?, do: row.clicked, else: "–"}
            </td>
            <td class="p-2 text-right">{row.unsubscribed}</td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  attr :months, :list, required: true

  @doc "Open and click rates per month as horizontal bars."
  def months(assigns) do
    ~H"""
    <ul class="flex flex-col gap-3" id="campaign-stats-months">
      <li :for={month <- @months} class="grid grid-cols-[6rem_1fr] gap-3 items-center">
        <span class="text-sm text-gray-300">{Calendar.strftime(month.month, "%m/%Y")}</span>
        <div class="flex flex-col gap-1">
          <.bar
            label={dgettext("eventletter", "Opened")}
            rate={month.rates.opened}
            class="bg-emerald-600"
          />
          <.bar
            label={dgettext("eventletter", "Clicked")}
            rate={month.rates.clicked}
            class="bg-sky-600"
          />
        </div>
      </li>
    </ul>
    """
  end

  attr :label, :string, required: true
  attr :rate, :any, required: true
  attr :class, :string, required: true

  defp bar(assigns) do
    ~H"""
    <div class="flex items-center gap-2 text-sm">
      <span class="w-20 text-gray-400">{@label}</span>
      <span class="flex-grow h-3 bg-gray-800" aria-hidden="true">
        <span class={"block h-3 " <> @class} style={"width: #{@rate || 0}%"}></span>
      </span>
      <span class="w-14 text-right">{percent(@rate)}</span>
    </div>
    """
  end

  defp percent(nil), do: "–"
  defp percent(rate), do: "#{:erlang.float_to_binary(rate * 1.0, decimals: 1)} %"
end
