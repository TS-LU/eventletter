defmodule KeilaWeb.EventFormSections do
  @moduledoc """
  The sections of the event form: the links to them at the top, their
  headings and, after a failed save, which of them to check.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  # The fields of each section in the order of the form.
  @sections [
    when: [:type_id, :title, :starts_at, :ends_at, :time_zone, :all_day],
    place: [:location, :online_meeting_url, :meeting_point, :access_code, :access_code_in_emails],
    description: [:description, :external_url, :external_organiser],
    replies: [:reply_mode, :allow_maybe, :reply_deadline, :change_deadline],
    places: [:capacity, :visibility, :waitlist_enabled, :max_guests],
    emails: [:sender_id, :language, :template_id, :signatur, :invitation_text]
  ]

  @doc """
  The field to put the cursor in: the title, or after a failed save the first
  field with an error. `read_only` names fields that have no input.
  """
  def focus(changeset, read_only \\ [])

  def focus(%{action: nil}, _read_only), do: :title

  def focus(%{errors: errors}, read_only) do
    fields = Enum.flat_map(@sections, &elem(&1, 1)) -- read_only

    case errors do
      [] -> :title
      _ -> Enum.find(fields, &Keyword.has_key?(errors, &1))
    end
  end

  @doc "The links to the sections and, after a failed save, the sections to check."
  attr :changeset, Ecto.Changeset, required: true

  def navigation(assigns) do
    assigns =
      assigns
      |> assign(:names, Keyword.keys(@sections))
      |> assign(:failed, failed_sections(assigns.changeset))
      |> assign(:sentence, check_sentence())

    ~H"""
    <div
      :if={@failed != []}
      id="event-form-errors"
      role="alert"
      class="flex flex-wrap items-center gap-x-4 border border-red-500 rounded px-3 max-w-2xl mb-2"
    >
      <% [before, rest] = @sentence %>
      <span class="py-2">{String.trim(before)}</span>
      <a
        :for={name <- @failed}
        href={"#" <> id(name)}
        class="inline-flex items-center min-h-[2.75rem] underline"
      >
        {title(name)}
      </a>
      <span :if={String.trim(rest) != ""}>{String.trim(rest)}</span>
    </div>

    <nav aria-label={dgettext("eventletter", "Sections")} class="max-w-2xl">
      <ul class="flex flex-wrap gap-x-5">
        <li :for={name <- @names}>
          <a href={"#" <> id(name)} class="inline-flex items-center min-h-[2.75rem] underline">
            {title(name)}
          </a>
        </li>
      </ul>
    </nav>
    """
  end

  @doc "A section of the form with its heading."
  attr :name, :atom, required: true, values: Keyword.keys(@sections)
  slot :inner_block, required: true

  def section(assigns) do
    assigns = assign(assigns, :id, id(assigns.name))

    ~H"""
    <section id={@id} aria-labelledby={@id <> "-title"} tabindex="-1" class="flex flex-col gap-4">
      <h2 id={@id <> "-title"} class="text-xl border-t border-gray-700 pt-4 mt-2">
        {title(@name)}
      </h2>
      {render_slot(@inner_block)}
    </section>
    """
  end

  # Fixed ids, so that other pages can link to a section.
  defp id(name), do: "event-#{name}"

  defp failed_sections(%{action: nil}), do: []

  defp failed_sections(%{errors: errors}) do
    for {name, fields} <- @sections,
        Enum.any?(fields, &Keyword.has_key?(errors, &1)),
        do: name
  end

  # The words before and after the list of sections, wherever the translation
  # puts it.
  defp check_sentence do
    case String.split(dgettext("eventletter", "Please check: %{sections}", sections: "\n"), "\n") do
      [before, rest] -> [before, rest]
      [text] -> [text, ""]
    end
  end

  defp title(:when), do: dgettext("eventletter", "What and when")
  defp title(:place), do: dgettext("eventletter", "Place")
  defp title(:description), do: dgettext("eventletter", "Description")
  defp title(:replies), do: dgettext("eventletter", "Replies")
  defp title(:places), do: dgettext("eventletter", "Places and registration")
  defp title(:emails), do: dgettext("eventletter", "Emails")
end
