defmodule Keila.Polls.BusyTimes do
  @moduledoc """
  Compares the dates of a poll with the times of a calendar (ADR 0038).

  The result says for each date one of these, and nothing else about the
  calendar:

  - `:free` or `:busy`
  - `:all_day`: only whole-day entries, which can be a holiday or a birthday
  - `:day_entry`: the date is a whole day and there is an entry on it
  - `:unknown`: an entry could not be read, so the date can't be judged

  A wrong answer is worse than none. Whatever can't be read for certain, such as
  a time zone with a name of its own, makes the dates around it `:unknown`.
  """

  alias Keila.Polls.CalendarTimes
  alias Keila.SafeFetch

  @weekdays "(?:MO|TU|WE|TH|FR|SA|SU)"
  # What each part of a rule may contain. The library skips a value it doesn't
  # know and reads the rest, which would leave out dates without a word.
  @rule_parts %{
    "FREQ" => ~r/\A(DAILY|WEEKLY|MONTHLY|YEARLY)\z/,
    "UNTIL" => ~r/\A\d{8}(T\d{6}Z?)?\z/,
    "COUNT" => ~r/\A0*[1-9]\d{0,7}\z/,
    "INTERVAL" => ~r/\A0*[1-9]\d{0,3}\z/,
    "WKST" => ~r/\A#{@weekdays}\z/,
    "BYDAY" => ~r/\A([+-]?[1-5])?#{@weekdays}(,([+-]?[1-5])?#{@weekdays})*\z/,
    "BYMONTH" => ~r/\A(0?[1-9]|1[0-2])(,(0?[1-9]|1[0-2]))*\z/,
    # Not from both ends of a month at once: the library misses dates then.
    "BYMONTHDAY" =>
      ~r/\A(\+?(0?[1-9]|[12]\d|3[01])(,\+?(0?[1-9]|[12]\d|3[01]))*|-(0?[1-9]|[12]\d|3[01])(,-(0?[1-9]|[12]\d|3[01]))*)\z/,
    "BYSETPOS" => ~r/\A[+-]?[1-9]\d{0,2}(,[+-]?[1-9]\d{0,2})*\z/
  }
  @not_busy ~w(FREE WORKINGELSEWHERE)

  # For all recurring entries together. What is beyond counts as unknown.
  @max_occurrences 50_000
  @hour 3_600
  @day 86_400

  @type state :: :free | :busy | :all_day | :day_entry | :unknown
  @type result :: %{options: %{(id :: String.t()) => state()}, empty?: boolean()}

  @doc """
  Fetches the calendar at `url` and compares it with the dates of `poll`. The
  address, the calendar and its times don't leave the process that fetches them.
  """
  @spec fetch(String.t(), Keila.Polls.Poll.t(), keyword()) ::
          {:ok, result()} | {:error, SafeFetch.reason()}
  def fetch(url, poll, opts \\ []) do
    SafeFetch.get(url, CalendarTimes.collector(&{:ok, compare(&1, poll)}), opts)
  end

  @doc """
  Compares entries from `Keila.Polls.CalendarTimes` with the dates of `poll`.

  `empty?` is true when the calendar has nothing at all on the days in
  question. Then it may be the wrong calendar.
  """
  @spec compare([struct()], Keila.Polls.Poll.t()) :: result()
  def compare(entries, %{options: [_ | _] = options, time_zone: zone}) do
    dates = Enum.map(options, &{&1.id, &1.all_day, option_span(&1, zone)})
    days = Enum.map(options, &day_span(&1, zone))
    window = {days |> Enum.map(&elem(&1, 0)) |> Enum.min(DateTime), latest(days)}

    spans = without_library_log(fn -> spans(entries, window, zone) end)

    %{
      options: Map.new(dates, fn {id, all_day?, span} -> {id, state(spans, span, all_day?)} end),
      empty?: not Enum.any?(days, fn day -> Enum.any?(spans, &overlap?(&1, day)) end)
    }
  end

  defp latest(days), do: days |> Enum.map(&elem(&1, 1)) |> Enum.max(DateTime)

  defp option_span(%{all_day: true} = option, zone), do: day_span(option, zone)
  defp option_span(option, _zone), do: {option.starts_at, option_end(option)}

  # A date without an end counts as one hour, as in the calendar file.
  defp option_end(%{starts_at: starts_at, ends_at: ends_at}) do
    if ends_at && DateTime.after?(ends_at, starts_at),
      do: ends_at,
      else: DateTime.add(starts_at, @hour)
  end

  defp day_span(option, zone) do
    last = option.ends_at || option.starts_at

    {midnight(local_date(option.starts_at, zone), zone),
     midnight(local_date(last, zone), zone, 1)}
  end

  defp local_date(time, zone), do: time |> DateTime.shift_zone!(zone) |> DateTime.to_date()
  defp midnight(date, zone, plus \\ 0), do: date |> Date.add(plus) |> to_utc(zone)

  defp state(spans, span, all_day?) do
    kinds = for {kind, _, _} = other <- spans, overlap?(other, span), uniq: true, do: kind

    cond do
      all_day? and (:busy in kinds or :all_day in kinds) -> :day_entry
      :busy in kinds -> :busy
      :unknown in kinds -> :unknown
      :all_day in kinds -> :all_day
      true -> :free
    end
  end

  defp overlap?({_kind, from, to}, {first, last}) do
    # An entry without a length counts from the first moment of a date on.
    DateTime.before?(from, last) and
      (DateTime.after?(to, first) or (from == to and from == first))
  end

  # The library reports a rule without any date in the log, with the rule.
  defp without_library_log(fun) do
    before = Logger.get_process_level(self())
    Logger.put_process_level(self(), :none)

    try do
      fun.()
    after
      if before,
        do: Logger.put_process_level(self(), before),
        else: Logger.delete_process_level(self())
    end
  end

  # `{kind, from, to}` in UTC for everything that could touch the window
  defp spans(entries, window, zone) do
    # Before the cancelled ones are left out: they also replace a date of a series.
    replaced = for entry <- entries, key = replaced_key(entry, zone), into: MapSet.new(), do: key
    entries = Enum.reject(entries, &(first_value(&1, "STATUS") == "CANCELLED"))

    {spans, _left} =
      Enum.flat_map_reduce(entries, @max_occurrences, fn entry, left ->
        try do
          entry_spans(entry, replaced, window, zone, left)
        rescue
          _ -> {[doubt(entry)], left}
        catch
          :unreadable -> {[doubt(entry)], left}
        end
      end)

    Enum.filter(spans, &overlap?(&1, window))
  end

  # A single date of a series that was moved or changed has an entry of its own.
  # The series itself doesn't count on that date.
  defp replaced_key(entry, zone) do
    case properties(entry, "RECURRENCE-ID") do
      [property] -> {first_value(entry, "UID"), property |> time(entry, zone) |> start_utc(zone)}
      _ -> nil
    end
  rescue
    _ -> nil
  catch
    :unreadable -> nil
  end

  defp entry_spans(entry, replaced, {first, last}, zone, left) do
    if not entry.readable? or this_and_future?(entry), do: throw(:unreadable)

    start = entry |> property!("DTSTART") |> time(entry, zone)
    length = entry_length(entry, start, zone)
    kind = kind(entry, start)

    # Early enough for an occurrence that reaches into the window
    from = DateTime.add(first, -(length_in_seconds(length) + 2 * @day))

    {starts, left} =
      entry
      |> values("RRULE")
      |> Enum.reduce({[start], left}, fn {_, _, rule}, {starts, left} ->
        {more, left} = occurrences(rule, start, {from, last}, zone, left)
        {more ++ starts, left}
      end)

    left_out = MapSet.new(values(entry, "EXDATE"), &(&1 |> time(entry, zone) |> start_utc(zone)))
    uid = first_value(entry, "UID")
    replacement? = properties(entry, "RECURRENCE-ID") != []

    spans =
      for {start, length} <- Enum.map(starts, &{&1, length}) ++ extra_dates(entry, length, zone),
          from = start_utc(start, zone),
          from not in left_out,
          replacement? or {uid, from} not in replaced do
        {kind, from, end_utc(start, length, zone)}
      end

    if left <= 0, do: {[{:unknown, first, last} | spans], 0}, else: {spans, left}
  end

  defp kind(entry, start) do
    cond do
      first_value(entry, "TRANSP") == "TRANSPARENT" -> :not_busy
      first_value(entry, "X-MICROSOFT-CDO-BUSYSTATUS") in @not_busy -> :not_busy
      is_struct(start, Date) -> :all_day
      true -> :busy
    end
  end

  # `RANGE=THISANDFUTURE` changes the rest of a series. No common calendar writes
  # it, and it can't be guessed.
  defp this_and_future?(entry) do
    Enum.any?(properties(entry, "RECURRENCE-ID"), fn {_, params, _} -> params["RANGE"] != nil end)
  end

  ## Recurring entries

  defp occurrences(_rule, _start, _range, _zone, left) when left <= 0, do: {[], left}

  defp occurrences(rule, start, {from, last}, zone, left) do
    rule =
      rule
      |> rule_parts(start)
      |> complete(start, zone)
      |> then(&ICal.Recurrence.from_ics("RRULE:" <> &1))

    if is_nil(rule), do: throw(:unreadable)

    # The end is generous because of the time zones. Later ones don't matter.
    found =
      rule
      |> ICal.Recurrence.stream(
        start_date: skip_ahead(start, rule, from),
        end_date: ending(start, last)
      )
      |> Enum.take(left)

    {found, left - length(found)}
  end

  defp rule_parts(rule, start) do
    parts =
      for part <- String.split(rule, ";", trim: true) do
        with [name, value] <- String.split(part, "="),
             %Regex{} = allowed <- @rule_parts[name],
             true <- value =~ allowed do
          {name, value}
        else
          _ -> throw(:unreadable)
        end
      end

    rule = Map.new(parts)

    if map_size(rule) != length(parts) or not is_map_key(rule, "FREQ") or wrong?(rule, start),
      do: throw(:unreadable)

    rule
  end

  # Rules the library gets wrong, found by comparing it with another one. Weeks
  # and days counted over a year (BYWEEKNO, BYYEARDAY) belong to them as well;
  # they are missing in the list of parts.
  defp wrong?(%{"FREQ" => "YEARLY", "BYMONTH" => months}, start) do
    months |> String.split(",") |> Enum.map(&int/1) |> Enum.all?(&(&1 != start.month))
  end

  defp wrong?(%{"FREQ" => "YEARLY"} = rule, _start) do
    is_map_key(rule, "BYDAY") or is_map_key(rule, "BYMONTHDAY")
  end

  defp wrong?(%{"FREQ" => "WEEKLY", "BYMONTH" => _}, _start), do: true

  # The number in "2FR" has no meaning in a day or a week.
  defp wrong?(%{"FREQ" => frequency, "BYDAY" => days}, _start)
       when frequency in ~w(DAILY WEEKLY) do
    days =~ ~r/\d/
  end

  defp wrong?(_rule, _start), do: false

  # Says what a rule leaves open, because the library reads it differently: the
  # day of a month that some months don't have, and an end without a time zone.
  defp complete(rule, start, zone) do
    day? = is_map_key(rule, "BYDAY") or is_map_key(rule, "BYMONTHDAY")

    extra =
      cond do
        day? -> %{}
        rule["FREQ"] == "MONTHLY" -> %{"BYMONTHDAY" => start.day}
        rule["FREQ"] == "YEARLY" -> %{"BYMONTHDAY" => start.day, "BYMONTH" => start.month}
        true -> %{}
      end

    rule =
      if until = rule["UNTIL"], do: %{rule | "UNTIL" => rule_end(until, start, zone)}, else: rule

    extra |> Map.merge(rule) |> Enum.map_join(";", fn {name, value} -> "#{name}=#{value}" end)
  end

  # For whole days the last day, for times the last moment in UTC. Without a time
  # zone of its own the end is in the one of the start.
  defp rule_end(value, start, zone) do
    start_zone = if is_struct(start, Date), do: zone, else: start.time_zone
    entry = %{zone: start_zone}

    case {time({"UNTIL", %{}, value}, entry, start_zone), start} do
      {%Date{} = date, %Date{}} ->
        Calendar.strftime(date, "%Y%m%d")

      {%DateTime{} = time, %Date{}} ->
        time |> local_date(zone) |> Calendar.strftime("%Y%m%d")

      {%Date{} = date, _} ->
        date
        |> ICal.as_valid_datetime(~T[23:59:59], start_zone)
        |> to_utc(zone)
        |> Calendar.strftime("%Y%m%dT%H%M%SZ")

      {%DateTime{} = time, _} ->
        time |> to_utc(zone) |> Calendar.strftime("%Y%m%dT%H%M%SZ")
    end
  end

  # A daily or weekly rule without a count can start later in the same rhythm.
  # That saves going through years of the past.
  defp skip_ahead(start, %{frequency: frequency, count: nil, interval: interval}, from)
       when frequency in [:daily, :weekly] do
    step = interval * if(frequency == :daily, do: 1, else: 7)
    days = Date.diff(DateTime.to_date(from), to_date(start)) - 7

    if days > step, do: add_days(start, div(days, step) * step), else: start
  end

  defp skip_ahead(start, _rule, _from), do: start

  defp ending(%Date{}, last), do: last |> DateTime.to_date() |> Date.add(1)
  defp ending(%DateTime{}, last), do: DateTime.add(last, 1, :day)

  # Single dates next to the rule. They can have a length of their own.
  defp extra_dates(entry, length, zone) do
    for property <- values(entry, "RDATE") do
      case property do
        {name, params, value} when is_map_key(params, "VALUE") ->
          case String.split(value, "/") do
            [from, to] ->
              start = time({name, %{params | "VALUE" => "DATE-TIME"}, from}, entry, zone)
              {start, period_length(to, start, params, entry, zone)}

            _ ->
              {time(property, entry, zone), length}
          end

        property ->
          {time(property, entry, zone), length}
      end
    end
  end

  defp period_length("P" <> _ = duration, _start, _params, _entry, _zone), do: duration(duration)

  defp period_length(to, start, params, entry, zone) do
    seconds_between(start, time({"RDATE", Map.delete(params, "VALUE"), to}, entry, zone))
  end

  ## Lengths: `{:days, n}` or `{:seconds, n}`

  defp entry_length(entry, start, zone) do
    case {values(entry, "DTEND"), values(entry, "DURATION")} do
      {[property | _], _} -> length_until(start, time(property, entry, zone))
      {[], [{_, _, value} | _]} -> value |> duration() |> fit(start)
      {[], []} -> fit({:seconds, 0}, start)
    end
  end

  # Some programs write the same day as the end of a whole day.
  defp length_until(%Date{} = start, %Date{} = ending) do
    case Date.diff(ending, start) do
      days when days >= 0 -> {:days, max(days, 1)}
      _ -> throw(:unreadable)
    end
  end

  defp length_until(%DateTime{} = start, %DateTime{} = ending), do: seconds_between(start, ending)
  defp length_until(_, _), do: throw(:unreadable)

  defp seconds_between(start, ending) do
    case DateTime.diff(ending, start) do
      seconds when seconds >= 0 -> {:seconds, seconds}
      _ -> throw(:unreadable)
    end
  end

  defp fit({:seconds, seconds}, %Date{}), do: {:days, max(div(seconds, @day), 1)}
  defp fit(length, _start), do: length

  defp duration(value) do
    case Regex.run(
           ~r/\A\+?P(?:(\d{1,4})W)?(?:(\d{1,5})D)?(?:T(?:(\d{1,5})H)?(?:(\d{1,6})M)?(?:(\d{1,8})S)?)?\z/,
           value
         ) do
      [_ | [_ | _] = parts] ->
        parts
        |> Enum.map(&if(&1 == "", do: 0, else: String.to_integer(&1)))
        |> Enum.zip_reduce([7 * @day, @day, @hour, 60, 1], 0, &(&1 * &2 + &3))
        |> then(&{:seconds, &1})

      _ ->
        throw(:unreadable)
    end
  end

  defp length_in_seconds({:days, days}), do: days * @day
  defp length_in_seconds({:seconds, seconds}), do: seconds

  ## Times: a `Date` for whole days, a `DateTime` otherwise

  defp time({_name, params, value}, entry, zone) do
    case Regex.run(~r/\A(\d{4})(\d\d)(\d\d)(?:T(\d\d)(\d\d)(\d\d)(Z?))?\z/, value) do
      [_, year, month, day] ->
        date!(year, month, day)

      [_, year, month, day, hour, minute, second, utc] ->
        time = Time.new!(int(hour), int(minute), min(int(second), 59))

        zone =
          case {utc, params["TZID"], entry.zone} do
            {"Z", _, _} -> "Etc/UTC"
            {"", nil, nil} -> zone
            {"", nil, name} -> known_zone(name)
            {"", name, _} -> known_zone(name)
          end

        ICal.as_valid_datetime(date!(year, month, day), time, zone) || throw(:unreadable)

      _ ->
        throw(:unreadable)
    end
  end

  defp date!(year, month, day), do: Date.new!(int(year), int(month), int(day))
  defp int(digits), do: String.to_integer(digits)

  # Microsoft programs have their own names for the time zones.
  defp known_zone(name) do
    name = String.trim_leading(name, "/")

    Enum.find([name, ICal.Deserialize.Timezone.windows_to_olson(name)], fn candidate ->
      candidate && match?({:ok, _}, DateTime.now(candidate))
    end) || throw(:unreadable)
  end

  defp start_utc(start, zone), do: to_utc(start, zone)

  defp end_utc(%Date{} = start, length, zone) do
    midnight(start, zone, max(div(length_in_seconds(length), @day), 1))
  end

  defp end_utc(%DateTime{} = start, length, zone) do
    start |> to_utc(zone) |> DateTime.add(length_in_seconds(length))
  end

  defp to_utc(%DateTime{} = time, _zone), do: DateTime.shift_zone!(time, "Etc/UTC")

  defp to_utc(%Date{} = date, zone) do
    date |> ICal.as_valid_datetime(~T[00:00:00], zone) |> DateTime.shift_zone!("Etc/UTC")
  end

  defp to_date(%Date{} = date), do: date
  defp to_date(%DateTime{} = time), do: DateTime.to_date(time)

  defp add_days(%Date{} = date, days), do: Date.add(date, days)

  defp add_days(%DateTime{} = time, days) do
    time
    |> DateTime.to_date()
    |> Date.add(days)
    |> ICal.as_valid_datetime(DateTime.to_time(time), time.time_zone)
  end

  ## Doubt

  # The range an unreadable entry could be in, so that an old entry doesn't
  # spoil the whole comparison. A day more on both sides covers every time zone.
  defp doubt(entry) do
    starts = for name <- ["DTSTART", "RECURRENCE-ID"], date = rough_date(entry, name), do: date
    from = if starts == [], do: ~D[0001-01-01], else: Enum.min(starts, Date)
    to = if entry.readable?, do: rough_end(entry), else: ~D[9999-01-01]
    {:unknown, midnight(from, "Etc/UTC", -1), midnight(to, "Etc/UTC", 2)}
  end

  defp rough_end(entry) do
    far = ~D[9999-01-01]
    simple? = Enum.all?(~w(RRULE RDATE DURATION), &(properties(entry, &1) == []))

    cond do
      this_and_future?(entry) -> far
      simple? -> latest_date(entry) || far
      true -> far
    end
  end

  defp latest_date(entry) do
    dates = for name <- ["DTSTART", "DTEND"], date = rough_date(entry, name), do: date
    if dates != [], do: Enum.max(dates, Date)
  end

  defp rough_date(entry, name) do
    with [{_, _, value} | _] <- properties(entry, name),
         [_, year, month, day] <- Regex.run(~r/\A(\d{4})(\d\d)(\d\d)/, value),
         {:ok, date} <- Date.new(int(year), int(month), int(day)),
         true <- date.year in 1..9998 do
      date
    else
      _ -> nil
    end
  end

  ## Properties

  defp properties(entry, name), do: Enum.filter(entry.properties, &(elem(&1, 0) == name))

  defp property!(entry, name) do
    case properties(entry, name) do
      [property | _] -> property
      [] -> throw(:unreadable)
    end
  end

  defp first_value(entry, name) do
    with [{_, _, value} | _] <- properties(entry, name), do: value, else: (_ -> nil)
  end

  # Several dates can stand in one property, separated by commas. In a rule the
  # commas belong to its parts.
  defp values(entry, "RRULE"), do: properties(entry, "RRULE")

  defp values(entry, name) do
    for {name, params, value} <- properties(entry, name),
        value <- String.split(value, ",", trim: true),
        do: {name, params, value}
  end
end
