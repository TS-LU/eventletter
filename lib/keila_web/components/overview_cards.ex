defmodule KeilaWeb.OverviewCards do
  @moduledoc """
  Tiles of the project overview, in the same groups as the side menu.
  Two columns on a phone, three on a tablet, four on a wide screen.
  """
  use Phoenix.Component
  import KeilaWeb.IconHelper, only: [render_icon: 1]

  attr :id, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true

  @doc "A group of tiles with a heading."
  def group(assigns) do
    ~H"""
    <section class="flex flex-col gap-2" aria-labelledby={@id}>
      <h2 id={@id} class="text-xs font-semibold uppercase tracking-wider text-gray-400">
        {@title}
      </h2>
      <div class="overview-tiles">
        {render_slot(@inner_block)}
      </div>
    </section>
    """
  end

  attr :href, :string, required: true
  attr :icon, :atom, required: true
  attr :title, :string, required: true
  attr :detail, :string, default: nil

  @doc "One tile that links to a page of the project."
  def card(assigns) do
    ~H"""
    <a href={@href} class="overview-tile">
      <span class="overview-tile__icon">{render_icon(@icon)}</span>
      <span class="overview-tile__text">
        <span class="overview-tile__title">
          {KeilaWeb.EventletterMenu.soft_hyphens(@title)}
        </span>
        <span :if={@detail} class="overview-tile__detail">{@detail}</span>
      </span>
    </a>
    """
  end
end
