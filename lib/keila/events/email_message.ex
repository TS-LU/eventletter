defmodule Keila.Events.EmailMessage do
  @moduledoc """
  Turns one event email into the parameters for
  `Keila.Mailings.TransactionalMessage`.

  The notification worker, the preview and the test email (ADR 0009) all use
  this module, so the preview shows exactly what is sent.
  """

  alias Keila.Events.{Emails, Event, Participant}

  # Replaced by the real link once the message (and its id) exists.
  @unsubscribe_placeholder "https://unsubscribe.invalid/eventletter-placeholder"

  @doc "Placeholder for the unsubscribe link in the rendered HTML."
  @spec unsubscribe_placeholder() :: String.t()
  def unsubscribe_placeholder, do: @unsubscribe_placeholder

  @doc """
  Returns the message parameters and the built content for one email of
  `kind` to `participant`.
  """
  @spec params(atom() | {:message, struct()}, Event.t(), Participant.t(), list()) ::
          {map(), %Emails.Content{}}
  def params(kind, %Event{} = event, %Participant{} = participant, attachments) do
    template = event_template(event)
    colors = if template, do: Emails.template_colors(template.assigns), else: %{}

    content =
      kind
      |> Emails.build(event, participant, attachments, colors)
      |> Emails.with_closing(event.project_id, template)

    {message_params(kind, event, template, participant.contact_id, content), content}
  end

  @doc """
  The HTML template of an event or a date poll (ADR 0007), or `nil` when it
  has none or the template is not of type HTML.
  """
  @spec template(map()) :: Keila.Templates.Template.t() | nil
  def template(owner), do: event_template(owner)

  @doc """
  Message parameters for content built elsewhere with the layout of event
  emails, for example the emails of date polls. `owner` has `sender_id`,
  `signatur`, `template_id` and `project_id`.
  """
  @spec content_params(map(), Keila.Templates.Template.t() | nil, term(), %Emails.Content{}) ::
          map()
  def content_params(owner, template, contact_id, %Emails.Content{} = content),
    do: message_params(nil, owner, template, contact_id, content)

  # The finished texts go in as assigns, so organiser content is never
  # parsed as Liquid (see Keila.Events.Emails). With a Keila HTML template,
  # the content goes into its slots (see `Emails.slot_names/0`) and the
  # template gets the assigns `signatur` and `unsubscribe_link`.
  defp message_params(notification_kind, event, template, contact_id, content) do
    base = %{
      "type" => "html",
      "sender_id" => event.sender_id,
      "contact_id" => contact_id,
      "subject" => "{{ subject }}"
    }

    case template do
      nil ->
        Map.merge(base, %{
          "html_body" => "{{ body }}",
          "assigns" => %{"subject" => content.subject, "body" => content.html_body}
        })

      template ->
        slots = template_slots(template, content)

        Map.merge(base, %{
          "template_id" => template.id,
          "html_content" => Map.new(slots, fn {name, _} -> {name, "{{ slot_#{name} }}"} end),
          "assigns" =>
            slots
            |> Map.new(fn {name, html} -> {"slot_" <> name, html} end)
            |> Map.merge(%{
              "subject" => content.subject,
              "signatur" => event.signatur || "",
              "event" => %{"access_code" => template_access_code(event, notification_kind)},
              "unsubscribe_link" => @unsubscribe_placeholder
            })
        })
    end
  end

  # ADR 0003: `{{ event.access_code }}`, unless the code is left out of emails.
  defp template_access_code(%Event{access_code_in_emails: false}, _kind), do: nil
  defp template_access_code(_event, :cancellation), do: nil
  defp template_access_code(%Event{access_code: code}, _kind), do: code
  defp template_access_code(_owner, _kind), do: nil

  defp event_template(%{template_id: nil}), do: nil

  defp event_template(%{template_id: _, project_id: _} = event) do
    case Keila.Templates.get_project_template(event.project_id, event.template_id) do
      %{type: :html} = template -> template
      _other -> nil
    end
  end

  # Content of slots the template does not declare goes into `main`. Without
  # any of the extra slots, `main` gets the whole content in its usual order.
  defp template_slots(template, content) do
    declared =
      template.html_body
      |> Keila.Templates.ContentSlots.get_content_slots(mode: :html)
      |> MapSet.new(& &1.name)

    extra = Enum.filter(Emails.slot_names() -- ["main"], &MapSet.member?(declared, &1))

    if extra == [] do
      %{"main" => content.html_content}
    else
      # Declared slots without content stay empty instead of showing the
      # template's default content.
      own = Map.new(extra, &{&1, Map.get(content.html_slots, &1, "")})

      main =
        Emails.slot_names()
        |> Enum.reject(&(&1 in extra))
        |> Enum.map(&Map.get(content.html_slots, &1))
        |> Enum.reject(&is_nil/1)
        |> Enum.join("\n")

      Map.put(own, "main", main)
    end
  end
end
