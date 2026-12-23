defmodule KeilaWeb.PlaceholderButtons do
  @moduledoc """
  Buttons that insert placeholders such as `%Vorname%` at the cursor of the
  subject or the text of a campaign (`Keila.SimplePlaceholders`). The script is
  `assets/js/editor/placeholder-buttons.js`.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.SimplePlaceholders

  attr :id, :string, default: "placeholder-buttons"

  def placeholder_buttons(assigns) do
    assigns = assign(assigns, :locale, Gettext.get_locale())

    ~H"""
    <%!-- shown by the script; without it, placeholders can still be typed --%>
    <div
      id={@id}
      hidden
      class="placeholder-buttons"
      role="group"
      aria-labelledby={"#{@id}-label"}
      phx-update="ignore"
      data-placeholder-buttons
    >
      <span id={"#{@id}-label"} class="placeholder-buttons__label">
        {dgettext("eventletter", "Insert a placeholder")}
      </span>
      <button
        :for={key <- SimplePlaceholders.keys()}
        type="button"
        class="button"
        title={SimplePlaceholders.text(key, @locale)}
        data-insert-text={SimplePlaceholders.text(key, @locale)}
      >
        {label(key)}
      </button>
      <p
        class="placeholder-buttons__help"
        aria-live="polite"
        data-help={help(@locale)}
        data-note={dgettext("eventletter", "Click into the subject or the text first.")}
      >
        {help(@locale)}
      </p>
    </div>
    """
  end

  defp help(locale) do
    dgettext(
      "eventletter",
      "If the name is missing, the placeholder is left out: “Hello %{placeholder},” becomes “Hello,”.",
      placeholder: SimplePlaceholders.text(:first_name, locale)
    )
  end

  defp label(:first_name), do: dgettext("eventletter", "First name")
  defp label(:name), do: dgettext("eventletter", "Full name")
  defp label(:email), do: dgettext("eventletter", "Email address")
end
