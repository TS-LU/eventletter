defmodule KeilaWeb.EventQuestionsForm do
  @moduledoc """
  The questions of an event in the form of the organiser (ADR 0044): one
  folded block per possible question.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Events.{Event, Question}

  attr(:changeset, :map, required: true)
  attr(:project_id, :any, required: true)

  def fields(assigns) do
    assigns =
      assigns
      |> assign(:rows, rows(assigns.changeset))
      |> assign(:ready?, Keila.Privacy.ready?(assigns.project_id))
      |> assign(:managed?, Application.get_env(:keila, Keila.Notices, [])[:managed] == true)

    ~H"""
    <fieldset class="form-row flex flex-col gap-2" id="event-questions">
      <legend>{dgettext("eventletter", "Questions with the reply (optional)")}</legend>
      <p class="text-sm text-gray-400">
        {dgettext(
          "eventletter",
          "Up to five questions for the reply page and the public registration page, for example the choice of a meal. Nobody has to answer. Mark every question about health, such as allergies or access needs. Do not ask about religion, political opinion, origin, trade union membership or sex life, and use neutral options such as \"vegetarian\" or \"no pork\"."
        )}
      </p>
      <p :if={not @ready?} class="text-sm text-yellow-300">
        {dgettext(
          "eventletter",
          "Questions and guest names appear on the public pages only once the privacy details of the project are complete."
        )}
      </p>
      <%!-- Without this, removing every question would send nothing. --%>
      <input type="hidden" name="event[questions][9][label]" value="" />
      <details
        :for={{row, index} <- Enum.with_index(@rows)}
        class="border border-gray-700 rounded p-3"
        open={row.errors != []}
      >
        <summary class="cursor-pointer py-1 [overflow-wrap:anywhere]">
          {dgettext("eventletter", "Question %{number}", number: index + 1)}
          <span :if={row.label != ""}>: {row.label}</span>
        </summary>
        <div class="flex flex-col gap-2 pt-2">
          <p :for={error <- row.errors} class="invalid-feedback" role="alert">
            {KeilaWeb.ErrorHelpers.translate_error(error)}
          </p>
          <input :if={row.id} type="hidden" name={"event[questions][#{index}][id]"} value={row.id} />
          <label class="flex flex-col gap-1">
            {dgettext("eventletter", "Question")}
            <input
              type="text"
              name={"event[questions][#{index}][label]"}
              value={row.label}
              maxlength="200"
              class="text-black w-full"
            />
          </label>
          <label class="flex flex-col gap-1">
            {dgettext("eventletter", "Kind of answer")}
            <select name={"event[questions][#{index}][kind]"} class="text-black w-full sm:w-64">
              <option :for={kind <- Question.kinds()} value={kind} selected={row.kind == "#{kind}"}>
                {kind_label(kind)}
              </option>
            </select>
          </label>
          <label class="flex flex-col gap-1">
            {dgettext("eventletter", "Health information")}
            <select
              name={"event[questions][#{index}][health_purpose]"}
              class="text-black w-full sm:w-64"
            >
              <option value="">{dgettext("eventletter", "No")}</option>
              <option value="catering" selected={row.health_purpose == "catering"}>
                {dgettext("eventletter", "Yes, for the catering")}
              </option>
              <option value="access" selected={row.health_purpose == "access"}>
                {dgettext("eventletter", "Yes, for access and participation")}
              </option>
            </select>
          </label>
          <p :if={@managed?} class="text-sm text-gray-400">
            {dgettext(
              "eventletter",
              "Tell your provider before you collect health information (data processing agreement, section 11)."
            )}
          </p>
          <label class="flex flex-col gap-1">
            {dgettext("eventletter", "Options of a choice, one per line")}
            <textarea
              name={"event[questions][#{index}][options_text]"}
              rows="3"
              class="text-black w-full"
            >{row.options_text}</textarea>
          </label>
        </div>
      </details>
      <p class="text-sm text-gray-400">
        {dgettext(
          "eventletter",
          "To remove a question, empty its text. Its answers are deleted when you save, also after a change to the text or purpose of a health question."
        )}
      </p>
    </fieldset>
    """
  end

  defp kind_label(:text), do: dgettext("eventletter", "Short text")
  defp kind_label(:choice), do: dgettext("eventletter", "Choice of one option")
  defp kind_label(:yes_no), do: dgettext("eventletter", "Yes or no")

  # What was sent if the form came back, otherwise the stored questions; then
  # empty rows up to the maximum.
  defp rows(changeset) do
    rows =
      case (changeset.params || %{})["questions"] do
        nil -> Enum.map(Ecto.Changeset.get_field(changeset, :questions) || [], &stored_row/1)
        sent -> sent_rows(sent, changeset)
      end

    empty = %{id: nil, label: "", kind: "text", health_purpose: "", options_text: "", errors: []}
    rows ++ List.duplicate(empty, max(Event.max_questions() - length(rows), 0))
  end

  defp stored_row(question) do
    %{
      id: question.id,
      label: question.label || "",
      kind: "#{question.kind}",
      health_purpose: "#{question.health_purpose}",
      options_text: Enum.join(question.options || [], "\n"),
      errors: []
    }
  end

  defp sent_rows(sent, changeset) when is_list(sent) do
    changes =
      changeset
      |> Ecto.Changeset.get_change(:questions, [])
      |> Enum.reject(&(&1.action in [:replace, :delete]))

    sent
    |> Enum.with_index()
    |> Enum.map(fn {params, index} ->
      errors =
        case Enum.at(changes, index) do
          %Ecto.Changeset{errors: errors} -> Enum.map(errors, &elem(&1, 1))
          _ -> []
        end

      %{
        id: params["id"],
        label: params["label"] || "",
        kind: params["kind"] || "text",
        health_purpose: params["health_purpose"] || "",
        options_text: params["options_text"] || "",
        errors: if(changeset.action, do: errors, else: [])
      }
    end)
  end

  # A form that came back before its questions were read, with rows by number.
  defp sent_rows(sent, changeset) when is_map(sent) do
    sent
    |> Enum.sort_by(fn {key, _} -> String.to_integer(key) end)
    |> Enum.map(&elem(&1, 1))
    |> Enum.reject(&(String.trim(&1["label"] || "") == ""))
    |> sent_rows(changeset)
  end

  defp sent_rows(_, _), do: []
end
