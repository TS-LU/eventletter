defmodule KeilaWeb.Appearance do
  @moduledoc """
  The switch between the light and the dark interface.

  The choice is stored in the browser (assets/js/hooks/eventletter-theme.js),
  so it applies per device. The default follows the setting of the device.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  attr :id, :string, required: true, doc: "unique on the page"
  attr :class, :string, default: nil

  def switch(assigns) do
    ~H"""
    <fieldset class={["el-theme", @class]}>
      <legend class="el-theme__label">{dgettext("eventletter", "Appearance")}</legend>
      <div class="el-theme__options">
        <label :for={{value, label} <- options()} class="el-theme__option">
          <input type="radio" name={"#{@id}-theme"} value={value} class="sr-only" data-theme-choice />
          <span>{label}</span>
        </label>
      </div>
    </fieldset>
    """
  end

  defp options do
    [
      {"auto", dgettext("eventletter", "Automatic")},
      {"dark", dgettext("eventletter", "Dark")},
      {"light", dgettext("eventletter", "Light")}
    ]
  end
end
