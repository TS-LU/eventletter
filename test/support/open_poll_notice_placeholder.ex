defmodule KeilaWeb.OpenPollNoticePlaceholder do
  @moduledoc "Marked placeholders for the privacy notice of open polls. Not a draft of the texts."
  @behaviour KeilaWeb.OpenPollNotice

  @impl true
  def first_level(_poll, settings, _project) do
    ["[PLACEHOLDER: first level, #{settings.retention_days} days]"] ++
      if(settings.show_totals, do: ["[PLACEHOLDER: counts]"], else: [])
  end

  @impl true
  def objection(_poll, _settings, _project), do: "[PLACEHOLDER: right to object]"

  @impl true
  def second_level(_poll, _settings, _project),
    do: [{"[PLACEHOLDER: heading]", ["[PLACEHOLDER: second level]"]}]
end
