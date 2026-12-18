defmodule Keila.Contacts.Form.Settings do
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  embedded_schema do
    field(:captcha_required, :boolean, default: true)
    field(:double_opt_in_required, :boolean, default: false)
    field(:double_opt_in_message, :string)
    field(:double_opt_in_url, :string)
    field(:csrf_disabled, :boolean, default: true)
    field(:intro_text, :string)
    field(:fine_print, :string)
    field(:body_bg_color, :string, default: "#e5e7eb")
    field(:form_bg_color, :string, default: "#f9fafb")
    field(:text_color, :string, default: "#111827")
    field(:submit_label, :string, default: "Submit")
    field(:submit_bg_color, :string, default: "#047857")
    field(:submit_text_color, :string, default: "#f9fafb")
    field(:input_bg_color, :string, default: "#ffffff")
    field(:input_border_color, :string, default: "#6b7280")
    field(:input_text_color, :string, default: "#111827")
    field(:success_text, :string)
    field(:success_url, :string)
    field(:failure_text, :string)
    field(:failure_url, :string)
    field(:welcome_enabled, :boolean, default: false)

    # DEPRECATED
    field(:double_opt_in_subject, :string)
    field(:double_opt_in_markdown_body, :string)
    field(:welcome_subject, :string)
    field(:welcome_markdown_body, :string)
  end

  def changeset(struct \\ %__MODULE__{}, params) do
    struct
    |> cast(params, [
      :captcha_required,
      :double_opt_in_required,
      :double_opt_in_message,
      :double_opt_in_url,
      :csrf_disabled,
      :intro_text,
      :fine_print,
      :body_bg_color,
      :form_bg_color,
      :text_color,
      :input_text_color,
      :input_bg_color,
      :input_border_color,
      :submit_label,
      :submit_bg_color,
      :submit_text_color,
      :success_text,
      :success_url,
      :failure_text,
      :failure_url,
      :welcome_enabled
    ])
    |> validate_colors()
    |> validate_urls()
  end

  # Eventletter: the colors go into a style attribute, the addresses into a redirect
  @color_fields [
    :body_bg_color,
    :form_bg_color,
    :text_color,
    :input_text_color,
    :input_bg_color,
    :input_border_color,
    :submit_bg_color,
    :submit_text_color
  ]

  @color ~r/\A(#[0-9a-fA-F]{3,8}|[a-zA-Z]{3,20}|rgba?\([0-9., %]{3,40}\))\z/

  @doc "True for a color that is safe in a style attribute."
  @spec color?(term()) :: boolean()
  def color?(value), do: is_binary(value) and Regex.match?(@color, value)

  defp validate_colors(changeset) do
    Enum.reduce(@color_fields, changeset, fn field, changeset ->
      validate_change(changeset, field, fn _, value ->
        if value in [nil, ""] or color?(value), do: [], else: [{field, "is not a color"}]
      end)
    end)
  end

  @doc "True for a web address that a form may send visitors to."
  @spec web_address?(term()) :: boolean()
  def web_address?(value),
    do: is_binary(value) and Regex.match?(~r/\Ahttps?:\/\/[^\x00-\x1f\x7f]+\z/, value)

  defp validate_urls(changeset) do
    Enum.reduce([:success_url, :double_opt_in_url, :failure_url], changeset, fn field,
                                                                                changeset ->
      validate_change(changeset, field, fn _, value ->
        # Liquid tags may hold spaces
        plain = Regex.replace(~r/\{\{.*?\}\}/, value || "", "x")

        if value in [nil, ""] or web_address?(plain),
          do: [],
          else: [{field, "is not a web address"}]
      end)
    end)
  end
end
