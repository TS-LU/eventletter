defmodule KeilaWeb.OverviewCards do
  @moduledoc """
  Cards of the project overview, in the same groups as the project menu.
  """
  use Phoenix.Component
  import KeilaWeb.IconHelper, only: [render_icon: 1]

  attr :id, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true

  @doc "A group of cards with a heading."
  def group(assigns) do
    ~H"""
    <section class="flex flex-col gap-3" aria-labelledby={@id}>
      <h2 id={@id} class="text-sm font-semibold uppercase tracking-wider text-gray-400">
        {@title}
      </h2>
      <div class="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {render_slot(@inner_block)}
      </div>
    </section>
    """
  end

  attr :href, :string, required: true
  attr :icon, :atom, required: true
  attr :title, :string, required: true
  attr :detail, :string, default: nil

  @doc "One card that links to a section of the project."
  def card(assigns) do
    ~H"""
    <a
      href={@href}
      class="card bg-gray-800 flex items-center gap-3 hover:bg-gray-700 focus:outline-none focus-visible:ring-2 focus-visible:ring-emerald-500"
    >
      <span class="inline-flex shrink-0 h-6 w-6">{render_icon(@icon)}</span>
      <span class="flex flex-col min-w-0">
        <span class="text-lg font-light text-white [overflow-wrap:anywhere]">{@title}</span>
        <span :if={@detail} class="text-sm text-gray-300">{@detail}</span>
      </span>
    </a>
    """
  end
end
