defmodule Keila.Mailings.Renderer do
  @moduledoc """
  Module for rendering message content with Liquid and template logic.

  Message bodies are rendered with a `BodyRenderer` module specific to the input `type`.
  """

  alias Keila.Contacts
  alias Keila.Contacts.Contact
  alias KeilaWeb.Router.Helpers, as: Routes
  alias Keila.Templates.Template
  alias __MODULE__.Input
  alias __MODULE__.Output
  alias __MODULE__.BodyRenderer
  import __MODULE__.LiquidRenderer

  @doc """
  Renders an `Input` into an `Output` (subject + bodies).

  If an error occurred during rendering, the output stuct sets `valid?` to `false`
  and adds error strings to `errors`. Invalid outputs must not be sent out as emails.

  For more details on the `Input` and `Output` data structures refer to the
  respective module documentation.
  """
  @spec render(Input.t()) :: Output.t()
  def render(%Input{} = input) do
    input = with_unsubscribe_alias(input)
    assigns = build_assigns(input)

    %Output{}
    |> render_subject(input, assigns)
    |> render_body(input, assigns)
    |> then(fn output ->
      valid? = output.valid? and Enum.empty?(output.errors)
      errors = Enum.reverse(output.errors)
      %{output | valid?: valid?, errors: errors}
    end)
  rescue
    e ->
      %Output{valid?: false, errors: ["Unexpected render error: #{Exception.message(e)}"]}
  end

  defp build_assigns(input) do
    input.assigns
    |> put_template_assigns(input.template)
    |> Map.put_new("contact", contact_assigns(input))
    |> Map.put_new("assets_url", Routes.static_url(KeilaWeb.Endpoint, "/"))
    |> process_assigns()
    |> render_campaign_subject()
  end

  # Eventletter: layouts show `campaign.subject` as the title of the email, so
  # Liquid and placeholders in it are rendered like in the subject itself. Not
  # every layout escapes it, so the values of the contact bring no markup.
  defp render_campaign_subject(%{"campaign" => %{"subject" => subject} = campaign} = assigns)
       when is_binary(subject) do
    with true <- String.contains?(subject, "{"),
         {:ok, rendered} <- render_liquid(subject, without_markup(assigns)) do
      Map.put(assigns, "campaign", %{campaign | "subject" => rendered})
    else
      _ -> assigns
    end
  end

  defp render_campaign_subject(assigns), do: assigns

  defp without_markup(assigns) do
    Enum.reduce(["contact", "placeholders"], assigns, fn key, assigns ->
      Map.replace_lazy(assigns, key, &remove_markup/1)
    end)
  end

  # A straight apostrophe could end an attribute, the typographic one cannot
  defp remove_markup(text) when is_binary(text),
    do: text |> String.replace(["<", ">", "\""], "") |> String.replace("'", "’")

  defp remove_markup(list) when is_list(list), do: Enum.map(list, &remove_markup/1)

  defp remove_markup(map) when is_map(map) and not is_struct(map),
    do: Map.new(map, fn {key, value} -> {key, remove_markup(value)} end)

  defp remove_markup(other), do: other

  defp put_template_assigns(assigns, %Template{assigns: template_assigns = %{}}),
    do: Map.merge(template_assigns, assigns)

  defp put_template_assigns(assigns, _), do: assigns

  defp contact_assigns(%Input{contact: contact = %Contact{}}) do
    contact
    |> process_assigns()
    |> Map.put("display_name", Contacts.display_name(contact))
  end

  defp contact_assigns(%Input{recipient_email: email, recipient_name: name}),
    do: %{"email" => email, "display_name" => name, "data" => %{}}

  defp render_subject(output, input, assigns) do
    case render_liquid(input.subject || "", assigns) do
      {:ok, rendered} ->
        %{output | subject: rendered}

      {:error, error} ->
        %{output | subject: input.subject, errors: [error | output.errors]}
    end
  end

  defp render_body(output, input = %Input{type: :mjml}, assigns),
    do: BodyRenderer.Mjml.render(output, input, assigns)

  defp render_body(output, input = %Input{type: :html}, assigns),
    do: BodyRenderer.Html.render(output, input, assigns)

  defp render_body(output, input = %Input{type: :text}, assigns),
    do: BodyRenderer.Text.render(output, input, assigns)

  defp render_body(output, input = %Input{type: :block}, assigns),
    do: BodyRenderer.Block.render(output, input, assigns)

  defp render_body(output, input = %Input{type: :markdown}, assigns),
    do: BodyRenderer.Markdown.render(output, input, assigns)

  @doc "Derives a plain-text representation from rendered HTML."
  @spec html_to_text(String.t()) :: String.t()
  def html_to_text(html) when is_binary(html) do
    case Floki.parse_document(html) do
      {:ok, tree} ->
        tree
        |> body_or_tree()
        |> Floki.text(sep: " ", style: false)
        |> String.replace(~r/\s+/, " ")
        |> String.trim()

      _ ->
        ""
    end
  end

  defp body_or_tree(tree) do
    case Floki.find(tree, "body") do
      [] -> tree
      body -> body
    end
  end

  # Eventletter: the text layout shipped before used `unsubscribe_url`; copies
  # of it keep working.
  defp with_unsubscribe_alias(%Input{assigns: %{"unsubscribe_link" => link} = assigns} = input),
    do: %{input | assigns: Map.put_new(assigns, "unsubscribe_url", link)}

  defp with_unsubscribe_alias(input), do: input

  @doc """
  Renders an `Input` as a preview: injects a placeholder unsubscribe link and no
  tracking. Same result shape as `render/1`. Callers build the input from their
  source and personalize it with a sample contact.
  """
  @spec render_preview(Input.t()) :: Output.t()
  def render_preview(%Input{} = input) do
    input
    |> assign("unsubscribe_link", "#unsubscribe-preview-link")
    |> render()
  end

  @doc """
  Puts an assign into an `Input`.
  """
  @spec assign(Input.t(), String.t(), term()) :: Input.t()
  def assign(%Input{} = input, key, value) do
    %{input | assigns: Map.put(input.assigns, key, value)}
  end
end
