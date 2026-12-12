defmodule KeilaWeb.DossierStatsComponents do
  @moduledoc """
  Statistics of a dossier beyond the campaign sums (ADR 0023). Every list
  wraps on narrow screens instead of scrolling sideways.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  attr :days, :list, required: true

  def first_week(assigns) do
    ~H"""
    <ol class="flex flex-col gap-3" id="stats-first-week">
      <li :for={day <- @days} class="grid grid-cols-[4rem_1fr] gap-3 items-center">
        <span class="text-sm text-gray-300">
          {dgettext("eventletter", "Day %{day}", day: day.day)}
        </span>
        <div class="flex flex-col gap-1 min-w-0">
          <.bar
            label={dgettext("eventletter", "Opened")}
            rate={day.opened}
            class="bg-emerald-600"
          />
          <.bar label={dgettext("eventletter", "Clicked")} rate={day.clicked} class="bg-sky-600" />
        </div>
      </li>
    </ol>
    """
  end

  attr :label, :string, required: true
  attr :rate, :any, required: true
  attr :class, :string, required: true

  defp bar(assigns) do
    ~H"""
    <div class="flex items-center gap-2 text-sm">
      <span class="w-20 shrink-0 text-gray-400">{@label}</span>
      <span class="flex-grow h-3 bg-gray-800 min-w-0" aria-hidden="true">
        <span class={"block h-3 " <> @class} style={"width: #{@rate || 0}%"}></span>
      </span>
      <span class="w-16 shrink-0 text-right">{percent(@rate)}</span>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :entries, :list, required: true, doc: "maps with `:title`, `:href` and `:figures`"

  @doc "A list of entries, each with a title and labelled numbers."
  def figures(assigns) do
    ~H"""
    <ul class="flex flex-col gap-2" id={@id}>
      <li :for={entry <- @entries} class="bg-gray-800 p-3 flex flex-col gap-2">
        <a
          :if={entry.href}
          href={entry.href}
          class="hover:underline break-all touch-target"
          rel="noreferrer"
        >
          {entry.title}
        </a>
        <span :if={!entry.href} class="break-all">{entry.title}</span>
        <dl class="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-2">
          <div :for={{label, value} <- entry.figures}>
            <dt class="text-sm text-gray-400">{label}</dt>
            <dd class="text-lg">{value}</dd>
          </div>
        </dl>
      </li>
    </ul>
    """
  end

  @doc "A rate in percent, or a dash without a basis."
  def percent(nil), do: "–"
  def percent(rate), do: "#{:erlang.float_to_binary(rate * 1.0, decimals: 1)} %"
end
