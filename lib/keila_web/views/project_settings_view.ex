defmodule KeilaWeb.ProjectSettingsView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  @doc "Name of a tab as shown in the tab bar."
  def tab_title("general"), do: dgettext("eventletter", "General")
  def tab_title("texts"), do: dgettext("eventletter", "Texts")
  def tab_title("sending"), do: dgettext("eventletter", "Sending")
  def tab_title("appointments"), do: dgettext("eventletter", "Appointments and polls")

  @doc "Name of a language of the project."
  def language_name("de"), do: "Deutsch"
  def language_name("en"), do: "English"
  def language_name("fr"), do: "Français"
  def language_name("lb"), do: "Lëtzebuergesch"

  @doc "Choices of the language of events and polls."
  def appointment_language_options do
    [{dgettext("eventletter", "Same as the language of the texts"), ""}] ++
      Enum.map(Keila.ProjectSettings.Settings.languages(), &{language_name(&1), &1})
  end

  @doc "Choices of a default sender."
  def sender_options(senders) do
    [{dgettext("eventletter", "None, ask each time"), ""}] ++ Enum.map(senders, &{&1.name, &1.id})
  end

  @doc "Choices of a default layout."
  def template_options(templates) do
    [{dgettext("eventletter", "None, ask each time"), ""}] ++
      Enum.map(templates, &{&1.name, &1.id})
  end

  @doc "The time zones events offer; the zone already saved is added."
  def time_zone_options(current) do
    zones = KeilaWeb.EventView.time_zone_options()
    zones = if current in [nil, ""] or current in zones, do: zones, else: [current | zones]
    [{dgettext("eventletter", "Europe/Luxembourg (standard)"), ""}] ++ Enum.map(zones, &{&1, &1})
  end

  def language_options do
    [{dgettext("eventletter", "Language of the interface"), ""}] ++
      Enum.map(Keila.ProjectSettings.Settings.languages(), &{language_name(&1), &1})
  end
end
