defmodule KeilaWeb.OnlineMeetingField do
  @moduledoc """
  The field for the link to an online meeting in the forms of events, event
  templates and polls, with its help text and errors.
  """
  use Phoenix.Component

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:value, :any, required: true)
  attr(:label, :string, required: true)
  attr(:help, :string, required: true)
  attr(:errors, :list, default: [], doc: "Changeset errors of the field")
  attr(:autofocus, :boolean, default: false)

  def field(assigns) do
    ~H"""
    <label for={@id}>{@label}</label>
    <span :if={@errors != []} class="form-error-indicator"></span>
    <input
      type="url"
      id={@id}
      name={@name}
      value={@value}
      placeholder="https://"
      maxlength="2000"
      autocomplete="off"
      autofocus={@autofocus}
      class="text-black w-full min-w-0"
      aria-invalid={@errors != [] && "true"}
      aria-describedby={if @errors == [], do: "#{@id}_help", else: "#{@id}_errors #{@id}_help"}
    />
    <p :if={@errors != []} class="form-errors" id={"#{@id}_errors"}>
      <span :for={error <- @errors} class="invalid-feedback">
        {KeilaWeb.ErrorHelpers.translate_error(error)}
      </span>
    </p>
    <p class="text-sm text-gray-400" id={"#{@id}_help"}>{@help}</p>
    """
  end

  @doc "The errors of the field to show: only those of a changeset that was sent."
  def errors(%{action: nil}), do: []
  def errors(changeset), do: Keyword.get_values(changeset.errors, :online_meeting_url)
end
