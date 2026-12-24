defmodule KeilaWeb.ProjectSettingsView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  @doc "Name of a tab as shown in the tab bar."
  def tab_title("general"), do: dgettext("eventletter", "General")
  def tab_title("texts"), do: dgettext("eventletter", "Texts")
  def tab_title("sending"), do: dgettext("eventletter", "Sending")
  def tab_title("appointments"), do: dgettext("eventletter", "Appointments and polls")

  def tab_title("privacy"), do: dgettext("eventletter", "Privacy")
  def tab_title("data"), do: dgettext("eventletter", "Data")
  def tab_title("members"), do: dgettext("eventletter", "Members")

  @doc "Name of a missing privacy field."
  def missing_label(:data_controller),
    do: dgettext("eventletter", "name of the responsible party")

  def missing_label(:data_controller_address), do: dgettext("eventletter", "address")
  def missing_label(:data_controller_email), do: dgettext("eventletter", "email address")
  def missing_label(:supervisory_authority), do: dgettext("eventletter", "supervisory authority")

  def missing_label(:organisation_purposes),
    do: dgettext("eventletter", "purpose of the organisation")

  def missing_label(:dpo_contact),
    do: dgettext("eventletter", "contact of the data protection officer")

  @doc "One line of the privacy log in words."
  def privacy_log_text(%{action: "purposes", old_value: old, new_value: new}),
    do:
      dgettext("eventletter", "Purpose of the organisation: %{old} → %{new}",
        old: purposes_text(old),
        new: purposes_text(new)
      )

  def privacy_log_text(%{action: "retention", old_value: old, new_value: new}),
    do:
      dgettext("eventletter", "Months to keep registrations: %{old} → %{new}",
        old: old || dgettext("eventletter", "standard"),
        new: new || dgettext("eventletter", "standard")
      )

  def privacy_log_text(%{action: "assistant", new_value: nil}),
    do: dgettext("eventletter", "Names and answers for AI assistants: switched off")

  def privacy_log_text(%{action: "assistant", new_value: provider}),
    do:
      dgettext(
        "eventletter",
        "Names and answers for AI assistants: switched on for %{provider}, all points confirmed",
        provider: provider
      )

  def privacy_log_text(%{action: action}), do: action

  @doc "Why AI assistants cannot get names and answers."
  def assistant_locked_text,
    do:
      dgettext(
        "eventletter",
        "Not available because the question about the purpose of the organisation is open in a project of this instance, or a project names a special purpose."
      )

  @doc "One retrieval of names by an AI assistant."
  def retrieval_text(%{tool: "list_participants", people: people}),
    do:
      dngettext(
        "eventletter",
        "Participants of an event: %{count} person",
        "Participants of an event: %{count} people",
        people
      )

  def retrieval_text(%{people: people}),
    do:
      dngettext(
        "eventletter",
        "Answers to a poll: %{count} person",
        "Answers to a poll: %{count} people",
        people
      )

  @doc "What has to be confirmed before AI assistants get names and answers (ADR 0043)."
  def assistant_confirmation("business_account"),
    do:
      dgettext(
        "eventletter",
        "We use a business account of our organisation with a data processing agreement, not a private account."
      )

  def assistant_confirmation("privacy_notice"),
    do: dgettext("eventletter", "Our privacy notice names the provider and the transfer.")

  def assistant_confirmation("no_special_data"),
    do:
      dgettext(
        "eventletter",
        "This project holds no special categories of data, such as health, religion or political opinion."
      )

  defp purposes_text(nil), do: dgettext("eventletter", "not answered")
  defp purposes_text(""), do: dgettext("eventletter", "none")

  defp purposes_text(value),
    do: value |> String.split(",") |> Enum.map_join(", ", &Keila.Privacy.purpose_label/1)

  @doc "Name of a role."
  def role_label(:responsible), do: dgettext("eventletter", "Responsible")
  def role_label(:editor), do: dgettext("eventletter", "Editing")
  def role_label(:helper), do: dgettext("eventletter", "Helping")
  def role_label(:reader), do: dgettext("eventletter", "Reading")

  @doc "What a role may do, in one sentence."
  def role_description(:responsible),
    do: dgettext("eventletter", "Everything, also sending and the settings.")

  def role_description(:editor),
    do:
      dgettext(
        "eventletter",
        "Prepares emails, events and polls and sends test emails. Does not send to the recipients."
      )

  def role_description(:helper),
    do: dgettext("eventletter", "Sees replies and participant lists and records attendance.")

  def role_description(:reader),
    do: dgettext("eventletter", "Sees numbers, sent emails and the archive.")

  @doc "Choices of a role."
  def role_options, do: Enum.map(Keila.Roles.roles(), &{role_label(&1), to_string(&1)})

  @doc "Levels of exports this instance allows."
  def export_level_options do
    instance = Keila.Exports.instance_level()

    allowed =
      for level <- Keila.Exports.levels(),
          not Keila.Exports.looser?(level, instance),
          do: {export_level_label(level), to_string(level)}

    standard =
      dgettext("eventletter", "As the instance allows: %{level}",
        level: export_level_label(instance)
      )

    [{standard, ""} | allowed]
  end

  @doc "Name of a level of exports."
  def export_level_label(:off), do: dgettext("eventletter", "No exports")
  def export_level_label(:summary), do: dgettext("eventletter", "Numbers and contents only")
  def export_level_label(:full), do: dgettext("eventletter", "Also lists of people")

  @doc "One line of the export log."
  def log_text(%{action: "level"} = entry) do
    dgettext("eventletter", "Exports changed from \"%{old}\" to \"%{new}\"",
      old: level_name(entry.old_level),
      new: level_name(entry.new_level)
    )
  end

  def log_text(entry) do
    dgettext("eventletter", "%{what} exported (%{purpose})",
      what: subject_label(entry.subject),
      purpose: KeilaWeb.ExportComponents.purpose_label(entry.purpose)
    )
  end

  defp level_name("off"), do: export_level_label(:off)
  defp level_name("summary"), do: export_level_label(:summary)
  defp level_name("full"), do: export_level_label(:full)

  defp subject_label("event_participants"), do: dgettext("eventletter", "Participant list")
  defp subject_label("poll_results"), do: dgettext("eventletter", "Poll results")
  defp subject_label("project_zip"), do: dgettext("eventletter", "All data of the project")
  defp subject_label(other), do: other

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
