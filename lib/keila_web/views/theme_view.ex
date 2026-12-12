defmodule KeilaWeb.ThemeView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  alias Keila.Themes

  def font_options do
    options =
      Enum.map(Themes.font_options(), fn
        {_label, "custom-heading"} ->
          {dgettext("eventletter", "Instance font for headings"), "custom-heading"}

        {_label, "custom-body"} ->
          {dgettext("eventletter", "Instance font for text"), "custom-body"}

        option ->
          option
      end)

    [{dgettext("eventletter", "Instance default"), ""} | options]
  end

  @doc "Font stacks by key, for the live preview."
  def font_stacks_json do
    Themes.font_keys()
    |> Map.new(&{&1, Themes.font_stack(&1)})
    |> Jason.encode!()
  end

  def min_text_contrast,
    do: Themes.min_text_contrast() |> :erlang.float_to_binary(decimals: 1)

  def min_contrast, do: Themes.min_contrast() |> :erlang.float_to_binary(decimals: 0)
end
