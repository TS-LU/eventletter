defmodule KeilaWeb.EventTemplateView do
  use KeilaWeb, :view

  import KeilaWeb.EventView,
    only: [reply_mode_label: 1, language_options: 0, time_zone_options: 0]

  @doc "Value of a payload key in the form."
  def value(changeset, key) do
    payload = Ecto.Changeset.get_field(changeset, :payload) || %{}
    payload[key]
  end

  @doc "Options of the reply mode select, as in the event form."
  def reply_mode_options, do: KeilaWeb.EventView.reply_mode_options()

  @doc "Language options of event emails."
  def languages, do: language_options()

  @doc "Time zone options."
  def time_zones, do: time_zone_options()

  @doc "One line with time, duration and reply mode of a template for the list."
  def summary(%{payload: payload}) do
    payload = payload || %{}

    time =
      cond do
        payload["all_day"] == true -> dgettext("eventletter", "All day")
        payload["start_time"] -> payload["start_time"]
        true -> nil
      end

    duration =
      case payload["duration_minutes"] do
        m when is_integer(m) and m > 0 ->
          dngettext("eventletter", "%{count} minute", "%{count} minutes", m)

        _ ->
          nil
      end

    mode =
      case payload["reply_mode"] do
        mode when is_binary(mode) -> reply_mode_label(String.to_existing_atom(mode))
        _ -> nil
      end

    [payload["title"], time, duration, mode, payload["location"]]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" · ")
  end

  @doc "True if `option` is the stored value of `key`."
  def selected?(changeset, key, option),
    do: to_string(value(changeset, key) || "") == to_string(option)
end
