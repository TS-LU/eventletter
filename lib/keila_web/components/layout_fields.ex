defmodule KeilaWeb.LayoutFields do
  @moduledoc """
  Form fields for the header and logo of a classic layout (ADR 0010, part 3).
  Used in Keila's layout editor and in the form for new layouts.
  """
  use Phoenix.Component
  use KeilaWeb.Gettext

  alias Keila.Layouts

  attr :name, :string,
    required: true,
    doc: "prefix of the input names, such as `template[assigns]`"

  attr :header, :string, default: ""
  attr :logo_url, :string, default: ""
  attr :logo_key, :string, default: nil
  attr :header_key, :string, default: nil
  attr :logo_error, :string, default: nil

  def header_fields(assigns) do
    assigns =
      assigns
      |> assign_new(:logo_input, fn -> assigns.logo_key || Layouts.logo_key() end)
      |> assign_new(:header_input, fn -> assigns.header_key || Layouts.header_key() end)

    ~H"""
    <div class="flex flex-col gap-2">
      <label for={"#{@name}[#{@logo_input}]"}>
        {dgettext("eventletter", "Logo")}<br />
        <span class="text-xs">
          {dgettext(
            "eventletter",
            "Link to an image, starting with https://. It is shown centred above the text. Leave empty for no logo."
          )}
        </span>
      </label>
      <input
        type="url"
        id={"#{@name}[#{@logo_input}]"}
        name={"#{@name}[#{@logo_input}]"}
        value={@logo_url}
        placeholder="https://"
        phx-debounce="500"
        class="text-black text-sm"
      />
      <p :if={@logo_error} class="text-sm text-red-400">{@logo_error}</p>

      <label for={"#{@name}[#{@header_input}]"}>
        {dgettext("eventletter", "Header")}<br />
        <span class="text-xs">
          {dgettext(
            "eventletter",
            "Text above the content of every email with this layout, for example the name of your club. Markdown works here. Leave empty for no header."
          )}
        </span>
      </label>
      <textarea
        id={"#{@name}[#{@header_input}]"}
        name={"#{@name}[#{@header_input}]"}
        rows="4"
        phx-debounce="500"
        class="text-black text-sm"
      >{@header}</textarea>
    </div>
    """
  end
end
