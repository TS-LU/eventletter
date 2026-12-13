defmodule KeilaWeb.PublicRegistrationView do
  use KeilaWeb, :view

  alias Keila.Events.Emails

  defdelegate format_when(event), to: Emails

  alias Keila.Privacy

  @doc "The fields that have an error, as a map for the template."
  def error_fields(%Ecto.Changeset{errors: errors}),
    do: Map.new(errors, fn {f, _} -> {f, true} end)

  def error_fields(_error), do: %{}

  defp controller_line(settings), do: Privacy.controller_line(settings)

  @doc "Period of retention in words, for example `3 months`."
  def period_text(settings) do
    months = Privacy.retention_months(settings)
    dngettext("events", "%{count} month", "%{count} months", months)
  end

  # First stage of the privacy notice (ADR 0032).
  @doc "First stage of the notice, shown next to the form."
  def notice_text(settings) do
    text =
      dgettext(
        "events",
        "We use your name and email address to register you for this event and to send you the confirmation and messages about it. Without these details, registration is not possible. We delete them %{period} after the event. Responsible: %{controller}. You have the rights of access, rectification, erasure and restriction, and you can object.",
        period: period_text(settings),
        controller: controller_line(settings)
      )

    if settings.dpo_appointed do
      text <>
        " " <>
        dgettext("events", "Data protection officer: %{contact}.", contact: settings.dpo_contact)
    else
      text
    end
  end

  # The consent for special categories of data.
  @doc "Text of the consent box."
  def consent_text(settings) do
    dgettext(
      "events",
      "I expressly consent to %{organisation} processing my details for this event. I am aware that this reveals my participation in an event of this organisation (%{purposes}). I can withdraw my consent at any time; then I am signed out.",
      organisation: settings.data_controller,
      purposes: Enum.map_join(settings.organisation_purposes, ", ", &Privacy.purpose_label/1)
    )
  end

  @doc "The details of the controller for the second stage of the notice."
  def controller_details(settings), do: controller_line(settings)

  def error_message(%Ecto.Changeset{errors: errors} = changeset) do
    if Keyword.has_key?(errors, :art9_consent) and map_size(error_fields(changeset)) == 1,
      do: dgettext("events", "Please tick the box to register."),
      else: dgettext("events", "Please check your name and email address.")
  end

  def error_message(:full),
    do: dgettext("events", "All places are taken.")

  def error_message(_reason),
    do: dgettext("events", "The registration is not possible right now.")
end
