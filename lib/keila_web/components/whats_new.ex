defmodule KeilaWeb.WhatsNew do
  @moduledoc """
  The "What's new" window after an update (`Keila.WhatsNew`). A native
  `<dialog>`: `assets/js/hooks/whats-new.js` opens it as a modal, Escape and
  the button close it.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  attr :entry, :map, required: true

  def dialog(assigns) do
    ~H"""
    <dialog
      data-whats-new
      aria-labelledby="whats-new-title"
      class="max-w-xl w-full rounded p-0 bg-gray-900 text-gray-50 backdrop:bg-black/60"
    >
      <div class="p-6 flex flex-col gap-4">
        <h2
          id="whats-new-title"
          tabindex="-1"
          data-whats-new-title
          class="text-2xl font-bold focus:outline-none"
        >
          {dgettext("eventletter", "What's new in version %{version}", version: @entry.version)}
        </h2>
        <div class="prose prose-invert max-w-none" data-test="whats-new-notes">
          {Phoenix.HTML.raw(@entry.html)}
        </div>
        <div class="flex flex-wrap items-center justify-between gap-4">
          <a href={Keila.WhatsNew.release_url(@entry.version)} class="underline touch-target">
            {dgettext("eventletter", "All changes")}
          </a>
          <form method="dialog">
            <button class="button button--cta">
              {dgettext("eventletter", "Close")}
            </button>
          </form>
        </div>
      </div>
    </dialog>
    """
  end
end
