defmodule KeilaWeb.ContentTemplateView do
  use KeilaWeb, :view

  @editor_types [:markdown, :block, :text, :mjml, :html]

  @doc "Editor types offered for a new campaign template."
  def editor_types, do: @editor_types

  @doc "Name of an editor type as shown in Keila's campaign screens."
  def editor_label(:markdown), do: gettext("Markdown")
  def editor_label(:block), do: gettext("Block")
  def editor_label(:text), do: gettext("Plain Text")
  def editor_label(:mjml), do: gettext("MJML")
  def editor_label(:html), do: gettext("HTML")
  def editor_label(_), do: ""

  @doc "Editor type of a stored campaign template."
  def editor_type(%{payload: %{"settings" => %{"type" => type}}}) when is_binary(type),
    do: String.to_existing_atom(type)

  def editor_type(_), do: nil

  @doc "Subject stored in a campaign template."
  def subject(%{payload: %{"subject" => subject}}) when is_binary(subject), do: subject
  def subject(_), do: ""

  @doc "Message for errors that are not changeset errors."
  def error_message(:limit_reached) do
    dgettext("eventletter", "A project can have up to %{count} templates.",
      count: Keila.ContentTemplates.max_per_project()
    )
  end

  def error_message(_), do: dgettext("eventletter", "The template could not be saved.")

  @doc """
  Name and description of a template as inputs inside the editor form. They
  are sent as `content_template[name]` and `content_template[description]`.
  """

  def inputs_for_template(assigns) do
    assigns = assign(assigns, :f, to_form(assigns.changeset, as: :content_template))

    ~H"""
    <div class="grid gap-4 md:grid-cols-2">
      <div class="flex flex-col">
        {label(@f, :name, dgettext("eventletter", "Template name"))}
        <%= with_validation(@f, :name) do %>
          {text_input(@f, :name, class: "text-black", required: true)}
        <% end %>
      </div>
      <div class="flex flex-col">
        {label(@f, :description, dgettext("eventletter", "Description (optional)"))}
        {text_input(@f, :description, class: "text-black")}
      </div>
    </div>
    """
  end
end
