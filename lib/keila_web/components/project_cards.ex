defmodule KeilaWeb.ProjectCards do
  @moduledoc """
  Cards of the project list: logo or initial of the project, its name and a few figures. The whole card opens the project.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend
  import KeilaWeb.IconHelper, only: [render_icon: 1]

  attr :href, :string, required: true
  attr :name, :string, required: true
  attr :summary, :map, required: true

  @doc "The card of one project."
  def card(assigns) do
    ~H"""
    <a href={@href} class="project-card">
      <span class="project-card__head">
        <.mark name={@name} theme={@summary.theme} />
        <span class="project-card__name">{@name}</span>
        <span class="project-card__arrow">{render_icon(:chevron_right)}</span>
      </span>
      <span class="project-card__figures">
        <span class="project-card__label">{dgettext("eventletter", "Contacts")}</span>
        <span class="project-card__value">{@summary.contacts}</span>
        <span class="project-card__label">{dgettext("eventletter", "Next event")}</span>
        <span class="project-card__value">
          <%= if event = @summary.next_event do %>
            {event.title}
            <.short_time
              datetime={event.starts_at}
              resolution={if event.all_day, do: "day", else: "short"}
              time_zone={event.time_zone}
            />
          <% else %>
            {dgettext("eventletter", "None planned")}
          <% end %>
        </span>
        <span class="project-card__label">{dgettext("eventletter", "Last email")}</span>
        <span class="project-card__value">
          <%= if campaign = @summary.last_campaign do %>
            {campaign.subject}
            <.short_time datetime={campaign.sent_at} />
          <% else %>
            {dgettext("eventletter", "None sent yet")}
          <% end %>
        </span>
      </span>
    </a>
    """
  end

  attr :datetime, DateTime, required: true
  attr :resolution, :string, default: "short"
  attr :time_zone, :string, default: nil

  # A short date and time, written by the script in the language of the
  # browser; in the time zone of an event, else in that of the browser.
  defp short_time(assigns) do
    ~H"""
    <span
      class="project-card__when"
      data-value={DateTime.to_iso8601(@datetime)}
      data-resolution={@resolution}
      data-time-zone={@time_zone}
      x-data="{}"
      x-init="Hooks.SetLocalDateTimeContent.mounted.call({el: $el})"
    >
      {Calendar.strftime(@datetime, "%d.%m.%Y, %H:%M")}
    </span>
    """
  end

  attr :href, :string, required: true
  attr :label, :string, required: true

  @doc "The card that creates another project."
  def new_card(assigns) do
    ~H"""
    <a href={@href} class="project-card project-card--new">
      <span class="project-card__plus">{render_icon(:plus)}</span>
      <span>{@label}</span>
    </a>
    """
  end

  attr :name, :string, required: true
  attr :theme, :map, required: true

  # Only a logo of the project itself; the logo of the instance would be the
  # same on every card.
  defp mark(assigns) do
    ~H"""
    <%= if @theme.logo_url && String.starts_with?(@theme.logo_url, "/theme/projects/") do %>
      <img class="project-card__logo" src={@theme.logo_url} alt="" />
    <% else %>
      <span class="project-card__initial" aria-hidden="true">
        {initial(@name)}
      </span>
    <% end %>
    """
  end

  defp initial(name) do
    name |> String.trim() |> String.first() |> to_string() |> String.upcase()
  end
end
