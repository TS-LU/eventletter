defmodule KeilaWeb.EventQuestions do
  @moduledoc """
  The questions of an event and the names of guests on the public pages, with
  their privacy notice (ADR 0044). All of them are optional.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Events.Answers
  alias Keila.ProjectSettings

  attr(:event, :map, required: true)
  attr(:prefix, :string, default: nil, doc: "Name of the form object, if any")
  attr(:stored, :map, default: nil, doc: "Stored answers of the participant")
  attr(:values, :map, default: nil, doc: "Answers as sent, by question id")
  attr(:consents, :map, default: %{})
  attr(:guest_names, :any, default: nil, doc: "List of names or text with one per line")

  def fields(assigns) do
    assigns = assigns |> assign(:asked?, Answers.asked?(assigns.event)) |> assign_values()

    ~H"""
    <div :if={@asked?} class="w-full flex flex-col gap-3" data-test="questions">
      <% privacy = ProjectSettings.get_or_new(@event.project_id) %>
      <p class="text-sm text-gray-700">
        {dgettext(
          "events",
          "%{controller} uses your answers and the names of your guests to organise this event. All questions are optional.",
          controller: privacy.data_controller
        )}
        <.notice_link event={@event} />
      </p>
      <label :if={Answers.guest_names?(@event)} class="flex flex-col gap-1">
        <span class="font-semibold">
          {dgettext("events", "Names of your guests (optional, one per line)")}
        </span>
        <textarea
          name={name(@prefix, "guest_names")}
          rows="3"
          maxlength="2000"
          class="border-2 border-gray-300 rounded p-2 w-full"
        >{names_text(@guest_names)}</textarea>
        <span class="text-sm text-gray-600">
          {dgettext("events", "Please tell your guests that you give their names.")}
        </span>
      </label>
      <div :for={question <- @event.questions} class="flex flex-col gap-1">
        <label class="flex flex-col gap-1">
          <span class="font-semibold [overflow-wrap:anywhere]">
            {question.label}
            <span class="font-normal text-gray-600">({dgettext("events", "optional")})</span>
          </span>
          <input
            :if={question.kind == :text}
            type="text"
            name={field_name(@prefix, "answers", question)}
            value={@shown[question.id]}
            maxlength="500"
            class="border-2 border-gray-300 rounded p-2 w-full"
          />
          <select
            :if={question.kind != :text}
            name={field_name(@prefix, "answers", question)}
            class="border-2 border-gray-300 rounded p-2 w-full sm:w-72"
          >
            <option value="">–</option>
            <option
              :for={{value, text} <- choices(question)}
              value={value}
              selected={@shown[question.id] == value}
            >
              {text}
            </option>
          </select>
        </label>
        <%= if Answers.health?(question) do %>
          <%!-- Explicit consent (Art. 9 GDPR), never ticked before the person did it. --%>
          <label class="flex gap-3 items-start min-h-[2.75rem]">
            <input
              type="hidden"
              name={field_name(@prefix, "seen", question)}
              value={Answers.fingerprint(question)}
            />
            <input
              type="checkbox"
              name={field_name(@prefix, "consents", question)}
              value="true"
              checked={@ticked[question.id]}
              class="mt-1 h-5 w-5 shrink-0"
            />
            <span>{consent_text(question, privacy)}</span>
          </label>
          <p class="text-sm text-gray-600">
            {dgettext(
              "events",
              "Without the tick, the entry is not saved. Only give details about other people if they agree; for children, if you have parental responsibility."
            )}
          </p>
        <% else %>
          <p :if={question.kind == :text} class="text-sm text-gray-600">
            {dgettext(
              "events",
              "Please do not enter details about health, religion or political opinion."
            )}
          </p>
        <% end %>
      </div>
    </div>
    """
  end

  attr(:event, :map, required: true)
  attr(:privacy, :map, required: true)

  @doc "The sections of the privacy notice about answers and guests."
  def notice(assigns) do
    assigns =
      assigns
      |> assign(:asked?, Answers.asked?(assigns.event))
      |> assign(:period, period(assigns.privacy))

    ~H"""
    <%= if @asked? do %>
      <h2 class="text-xl font-semibold">{dgettext("events", "Your details about the event")}</h2>
      <p>
        {dgettext(
          "events",
          "If you answer questions of the organisers or name guests, we use these details to organise the event (Art. 6(1)(f) GDPR, for a registration also (b)). The people who organise this event can see them. We delete answers and guest names %{period} after the event. If you decline, we delete them at once.",
          period: @period
        )}
      </p>
      <p :if={Enum.any?(@event.questions, &Answers.health?/1)}>
        {dgettext(
          "events",
          "We use health information only with your explicit consent (Art. 9(2)(a) GDPR) and delete it %{count} days after the event.",
          count: Answers.health_days()
        )}
      </p>
      <%= if Answers.guest_names?(@event) do %>
        <h2 class="text-xl font-semibold">{dgettext("events", "If you are named as a guest")}</h2>
        <p>
          {dgettext(
            "events",
            "If someone names you as a guest, we get your name from that person. We use it to organise the event (Art. 6(1)(f) GDPR) and delete it %{period} after the event. You have the rights named below and may object.",
            period: @period
          )}
        </p>
      <% end %>
    <% end %>
    """
  end

  attr(:event, :map, required: true)

  defp notice_link(assigns) do
    ~H"""
    <a
      href={
        KeilaWeb.Router.Helpers.public_event_path(
          KeilaWeb.Endpoint,
          :notice,
          Keila.PublicAddress.segment(@event)
        )
      }
      class="underline inline-flex items-center min-h-[2.75rem]"
      target="_blank"
      rel="noopener"
    >
      {dgettext("events", "Privacy notice")}
    </a>
    """
  end

  @doc "An answer as people read it."
  def answer_text(%{kind: :yes_no}, "yes"), do: dgettext("events", "Yes")
  def answer_text(%{kind: :yes_no}, "no"), do: dgettext("events", "No")
  def answer_text(_question, value), do: value

  # What was sent wins over what is stored; a stored consent stays ticked.
  defp assign_values(%{values: values} = assigns) when is_map(values) do
    ticked = Map.new(assigns.consents, fn {id, value} -> {id, value == "true"} end)
    shown = Map.filter(values, fn {_, value} -> is_binary(value) end)
    assigns |> assign(:shown, shown) |> assign(:ticked, ticked)
  end

  defp assign_values(assigns) do
    pairs = Answers.list(assigns.event, %{answers: assigns.stored})

    assigns
    |> assign(:shown, Map.new(pairs, fn {q, value} -> {q.id, value} end))
    |> assign(:ticked, Map.new(pairs, fn {q, _} -> {q.id, Answers.health?(q)} end))
  end

  defp consent_text(%{health_purpose: :catering}, privacy) do
    dgettext(
      "events",
      "I explicitly consent to %{controller} using this health information to plan the catering. I can withdraw this at any time by deleting the entry on my reply page. My participation stays.",
      controller: privacy.data_controller
    )
  end

  defp consent_text(%{health_purpose: :access}, privacy) do
    dgettext(
      "events",
      "I explicitly consent to %{controller} using this health information to plan access and participation. I can withdraw this at any time by deleting the entry on my reply page. My participation stays.",
      controller: privacy.data_controller
    )
  end

  defp period(privacy) do
    months = Keila.Privacy.retention_months(privacy)
    dngettext("events", "%{count} month", "%{count} months", months)
  end

  defp choices(%{kind: :yes_no} = question),
    do: Enum.map(["yes", "no"], &{&1, answer_text(question, &1)})

  defp choices(question), do: Enum.map(question.options, &{&1, &1})

  defp name(nil, field), do: field
  defp name(prefix, field), do: "#{prefix}[#{field}]"

  defp field_name(prefix, field, question), do: name(prefix, field) <> "[#{question.id}]"

  defp names_text(names) when is_list(names), do: Enum.join(names, "\n")
  defp names_text(names) when is_binary(names), do: names
  defp names_text(_), do: nil
end
