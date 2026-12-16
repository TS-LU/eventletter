defmodule Keila.CronOffset do
  @moduledoc """
  Shifts the times of the cron jobs by a number of minutes (Eventletter,
  `CRON_OFFSET_MINUTES`).

  Several instances on one server then do not run their nightly jobs at the same
  time. Every entry of the crontab is shifted, also entries that are added
  later. A form that cannot be shifted stops the start, so that no job runs at a
  time nobody chose.
  """

  @max_minutes 1439

  @doc "Reads the setting. Empty means 0."
  @spec parse!(String.t() | nil) :: 0..1439
  def parse!(value) when value in [nil, ""], do: 0

  def parse!(value) do
    case Integer.parse(value) do
      {minutes, ""} when minutes in 0..@max_minutes ->
        minutes

      _ ->
        raise ArgumentError,
              "CRON_OFFSET_MINUTES must be a whole number from 0 to #{@max_minutes}, " <>
                "not #{inspect(value)}"
    end
  end

  @doc "Applies the offset to the `Oban.Cron` entries of the Oban configuration."
  @spec apply_to(keyword(), 0..1439) :: keyword()
  def apply_to(oban_config, 0), do: oban_config

  def apply_to(oban_config, minutes) do
    Keyword.update!(oban_config, :plugins, fn plugins ->
      Enum.map(plugins, fn
        {Oban.Cron, options} ->
          {Oban.Cron, Keyword.update!(options, :crontab, &shift(&1, minutes))}

        plugin ->
          plugin
      end)
    end)
  end

  @doc "Shifts every entry of a crontab."
  @spec shift([tuple()], 0..1439) :: [tuple()]
  def shift(crontab, 0), do: crontab

  def shift(crontab, minutes) do
    Enum.map(crontab, fn entry ->
      put_elem(entry, 0, shift_expression(elem(entry, 0), minutes))
    end)
  end

  defp shift_expression(expression, minutes) do
    case String.split(expression) do
      [minute, hour, "*", "*", "*"] ->
        shift_time(number(minute), number(hour), minute, hour, minutes) ||
          unsupported!(expression)

      _ ->
        unsupported!(expression)
    end
  end

  # Every minute stays every minute.
  defp shift_time(_minute, _hour, "*", "*", _offset), do: "* * * * *"

  # Every n minutes, where n divides the hour.
  defp shift_time(_minute, _hour, "*/" <> step, "*", offset) do
    case number(step) do
      step when is_integer(step) and step > 0 and rem(60, step) == 0 ->
        minutes = Enum.to_list(rem(offset, step)..59//step)
        Enum.join(minutes, ",") <> " * * * *"

      _ ->
        nil
    end
  end

  # Once an hour
  defp shift_time(minute, _hour, _, "*", offset) when minute in 0..59,
    do: "#{rem(minute + offset, 60)} * * * *"

  # Once a day; the day is left when the time runs past midnight
  defp shift_time(minute, hour, _, _, offset) when minute in 0..59 and hour in 0..23 do
    total = rem(hour * 60 + minute + offset, 24 * 60)
    "#{rem(total, 60)} #{div(total, 60)} * * *"
  end

  defp shift_time(_minute, _hour, _, _, _offset), do: nil

  defp number(string) do
    case Integer.parse(string) do
      {number, ""} -> number
      _ -> nil
    end
  end

  defp unsupported!(expression) do
    raise ArgumentError,
          "CRON_OFFSET_MINUTES cannot shift the cron expression #{inspect(expression)}"
  end
end
