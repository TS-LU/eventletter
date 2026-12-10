defmodule KeilaWeb.EventSeriesView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  alias Keila.Events.{Emails, Event, Series}

  def frequency_options do
    [
      {dgettext("eventletter", "Weekly"), "weekly"},
      {dgettext("eventletter", "Monthly on the same day"), "monthly_day"},
      {dgettext("eventletter", "Monthly on the same weekday"), "monthly_weekday"},
      {dgettext("eventletter", "Yearly"), "yearly"}
    ]
  end

  def ordinal_options do
    [
      {dgettext("eventletter", "first"), 1},
      {dgettext("eventletter", "second"), 2},
      {dgettext("eventletter", "third"), 3},
      {dgettext("eventletter", "fourth"), 4},
      {dgettext("eventletter", "last"), -1}
    ]
  end

  @doc "Describes the rule of a series, for example \"Every 2 weeks on Monday\"."
  def describe(%Series{} = series) do
    weekday = weekday_name(Date.day_of_week(series.first_date))

    rule =
      case series.frequency do
        :weekly ->
          dngettext(
            "eventletter",
            "Every week on %{weekday}",
            "Every %{count} weeks on %{weekday}",
            series.interval,
            weekday: weekday
          )

        :monthly_day ->
          dngettext(
            "eventletter",
            "Every month on day %{day}",
            "Every %{count} months on day %{day}",
            series.interval,
            day: series.first_date.day
          )

        :monthly_weekday ->
          dngettext(
            "eventletter",
            "Every month on the %{ordinal} %{weekday}",
            "Every %{count} months on the %{ordinal} %{weekday}",
            series.interval,
            ordinal: ordinal_name(series.weekday_ordinal),
            weekday: weekday
          )

        :yearly ->
          dngettext(
            "eventletter",
            "Every year on %{date}",
            "Every %{count} years on %{date}",
            series.interval,
            date: Calendar.strftime(series.first_date, "%d.%m.")
          )
      end

    rule <> end_text(series)
  end

  defp end_text(%Series{until: %Date{} = until}),
    do:
      ", " <> dgettext("eventletter", "until %{date}", date: Calendar.strftime(until, "%d.%m.%Y"))

  defp end_text(%Series{count: count}) when is_integer(count),
    do: ", " <> dngettext("eventletter", "1 date", "%{count} dates", count)

  defp end_text(_series), do: ""

  defp ordinal_name(n) do
    Enum.find_value(ordinal_options(), "", fn {label, value} -> if value == n, do: label end)
  end

  defp weekday_name(1), do: dgettext("eventletter", "Monday")
  defp weekday_name(2), do: dgettext("eventletter", "Tuesday")
  defp weekday_name(3), do: dgettext("eventletter", "Wednesday")
  defp weekday_name(4), do: dgettext("eventletter", "Thursday")
  defp weekday_name(5), do: dgettext("eventletter", "Friday")
  defp weekday_name(6), do: dgettext("eventletter", "Saturday")
  defp weekday_name(7), do: dgettext("eventletter", "Sunday")

  def format_when(%Event{} = event), do: Emails.format_when(event)

  def state_label(%Event{} = event), do: KeilaWeb.EventView.state_label(event.state)
end
