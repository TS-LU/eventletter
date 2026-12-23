defmodule Keila.Polls.BusyTimesTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureLog

  alias Keila.Polls.{BusyTimes, CalendarTimes, Option, Poll}

  @zone "Europe/Luxembourg"

  # Friday, 19:00 to 21:00 in Luxembourg
  @date ~N[2027-02-12 19:00:00]
  @weekly [
    "DTSTART;TZID=Europe/Luxembourg:20200103T190000",
    "DTEND;TZID=Europe/Luxembourg:20200103T200000",
    "RRULE:FREQ=WEEKLY;BYDAY=FR"
  ]

  defp utc(local), do: local |> DateTime.from_naive!(@zone) |> DateTime.shift_zone!("Etc/UTC")

  defp option(from, to \\ nil, all_day? \\ false) do
    to = to || NaiveDateTime.add(from, 2, :hour)
    %Option{id: "#{from}", starts_at: utc(from), ends_at: utc(to), all_day: all_day?}
  end

  defp day(date) do
    midnight = NaiveDateTime.new!(date, ~T[00:00:00])
    option(midnight, midnight, true)
  end

  defp calendar(entries, head \\ []) do
    lines = ["BEGIN:VCALENDAR"] ++ head ++ List.flatten(entries) ++ ["END:VCALENDAR", ""]
    {state, step, finish} = CalendarTimes.collector()
    {:cont, state} = step.(Enum.join(lines, "\r\n"), state)
    {:ok, entries} = finish.(state)
    entries
  end

  defp entry(lines), do: ["BEGIN:VEVENT", lines, "END:VEVENT"]

  defp compare(entries, options) do
    BusyTimes.compare(entries, %Poll{time_zone: @zone, options: options})
  end

  defp state(lines, date \\ @date, head \\ [])

  defp state(lines, %NaiveDateTime{} = date, head), do: state(lines, option(date), head)
  defp state(lines, %Date{} = date, head), do: state(lines, day(date), head)

  defp state(lines, option, head) do
    %{options: options} = compare(calendar(entry(lines), head), [option])
    assert [state] = Map.values(options)
    state
  end

  describe "single entries" do
    test "busy when the times touch, free when they only meet" do
      assert state(["DTSTART:20270212T180000Z", "DTEND:20270212T190000Z"]) == :busy
      assert state(["DTSTART:20270212T170000Z", "DTEND:20270212T180000Z"]) == :free
      assert state(["DTSTART:20270212T200000Z", "DTEND:20270212T210000Z"]) == :free
      assert state(["DTSTART:20270210T170000Z", "DTEND:20270214T180000Z"]) == :busy
    end

    test "with a duration, or without an end" do
      assert state(["DTSTART:20270212T170000Z", "DURATION:PT1H30M"]) == :busy
      assert state(["DTSTART:20270212T170000Z", "DURATION:PT60M"]) == :free
      assert state(["DTSTART:20270205T180000Z", "DURATION:P1W"]) == :free
      assert state(["DTSTART:20270205T180000Z", "DURATION:P1WT1S"]) == :busy
      assert state(["DTSTART:20270212T190000Z"]) == :busy
      assert state(["DTSTART:20270212T180000Z"]) == :busy
      assert state(["DTSTART:20270212T200000Z"]) == :free
    end

    test "over midnight" do
      late = ["DTSTART:20270211T210000Z", "DTEND:20270212T010000Z"]
      assert state(late, ~N[2027-02-12 01:00:00]) == :busy
      assert state(late, ~N[2027-02-12 02:00:00]) == :free
      assert state(late, ~D[2027-02-12]) == :day_entry
    end

    test "time zones" do
      for zone <- [
            "Europe/Luxembourg",
            "/Europe/Luxembourg",
            "\"Europe/Luxembourg\"",
            "W. Europe Standard Time"
          ] do
        assert state([
                 "DTSTART;TZID=#{zone}:20270212T190000",
                 "DTEND;TZID=#{zone}:20270212T193000"
               ]) == :busy
      end

      york = ["DTSTART;TZID=America/New_York:20270212T130000", "DURATION:PT1H"]
      assert state(york) == :busy
      assert state(york, ~N[2027-02-12 13:00:00]) == :free
    end

    test "without a time zone in the one of the calendar, else in the one of the poll" do
      lines = ["DTSTART:20270212T190000", "DTEND:20270212T200000"]
      assert state(lines) == :busy
      assert state(lines, @date, ["X-WR-TIMEZONE:America/New_York"]) == :free
      new_york = ~N[2027-02-13 01:00:00]
      assert state(lines, new_york, ["X-WR-TIMEZONE:America/New_York"]) == :busy
      assert state(lines, @date, ["X-WR-TIMEZONE:Nowhere"]) == :unknown
    end

    test "cancelled entries and those that don't block time" do
      time = ["DTSTART:20270212T180000Z", "DTEND:20270212T190000Z"]
      assert state(["STATUS:CANCELLED" | time]) == :free
      assert state(["TRANSP:TRANSPARENT" | time]) == :free
      assert state(["X-MICROSOFT-CDO-BUSYSTATUS:FREE" | time]) == :free
      assert state(["X-MICROSOFT-CDO-BUSYSTATUS:TENTATIVE" | time]) == :busy
      assert state(["STATUS:TENTATIVE", "TRANSP:OPAQUE" | time]) == :busy
    end
  end

  describe "whole days" do
    test "are told apart from times" do
      assert state(["DTSTART;VALUE=DATE:20270211", "DTEND;VALUE=DATE:20270213"]) == :all_day
      assert state(["DTSTART;VALUE=DATE:20270211", "DTEND;VALUE=DATE:20270212"]) == :free
      assert state(["DTSTART;VALUE=DATE:20270212"]) == :all_day
      assert state(["DTSTART;VALUE=DATE:20270212", "DTEND;VALUE=DATE:20270212"]) == :all_day
      assert state(["DTSTART;VALUE=DATE:20270210", "DURATION:P3D"]) == :all_day
      assert state(["DTSTART;VALUE=DATE:20270210", "DURATION:P2D"]) == :free
      assert state(["DTSTART;VALUE=DATE:19800212", "RRULE:FREQ=YEARLY"]) == :all_day
    end

    test "a time counts more than a whole day" do
      entries =
        calendar([
          entry(["DTSTART;VALUE=DATE:20270212"]),
          entry(["DTSTART:20270212T180000Z", "DURATION:PT1H"])
        ])

      assert %{options: options} = compare(entries, [option(@date)])
      assert Map.values(options) == [:busy]
    end

    test "as a proposed date" do
      for lines <- [
            ["DTSTART:20270212T180000Z", "DURATION:PT1H"],
            ["DTSTART:20270211T230000Z", "DURATION:PT1M"],
            ["DTSTART:20270212T225900Z", "DURATION:PT1M"],
            ["DTSTART;VALUE=DATE:20270212"]
          ],
          do: assert(state(lines, ~D[2027-02-12]) == :day_entry)

      for lines <- [
            ["DTSTART:20270212T230000Z", "DURATION:PT1H"],
            ["DTSTART;VALUE=DATE:20270213"]
          ],
          do: assert(state(lines, ~D[2027-02-12]) == :free)
    end
  end

  describe "recurring entries" do
    test "weekly, also in summer" do
      assert state(@weekly) == :busy
      assert state(@weekly, ~N[2027-07-16 19:00:00]) == :busy
      assert state(@weekly, ~N[2027-07-16 20:00:00]) == :free
      assert state(@weekly, ~N[2027-02-11 19:00:00]) == :free
    end

    test "every second week keeps its rhythm" do
      lines = [
        "DTSTART;TZID=#{@zone}:20200103T190000",
        "DURATION:PT1H",
        "RRULE:FREQ=WEEKLY;INTERVAL=2"
      ]

      weeks = div(Date.diff(~D[2027-02-12], ~D[2020-01-03]), 7)
      [now, next] = if rem(weeks, 2) == 0, do: [:busy, :free], else: [:free, :busy]
      assert state(lines) == now
      assert state(lines, ~N[2027-02-19 19:00:00]) == next
    end

    test "around the change to and from summer time" do
      daily = ["DTSTART;TZID=#{@zone}:20270101T090000", "DURATION:PT1H", "RRULE:FREQ=DAILY"]

      for date <- [~D[2027-03-27], ~D[2027-03-28], ~D[2027-10-30], ~D[2027-10-31]] do
        assert state(daily, NaiveDateTime.new!(date, ~T[09:00:00])) == :busy
        assert state(daily, NaiveDateTime.new!(date, ~T[10:00:00])) == :free
      end

      # 02:30 doesn't exist on this day and is 03:30.
      gap = ["DTSTART;TZID=#{@zone}:20270328T023000", "DURATION:PT15M"]
      assert state(gap, ~N[2027-03-28 03:00:00]) == :busy
      # The night with 25 hours
      assert state(["DTSTART;VALUE=DATE:20271031"], ~N[2027-10-31 23:00:00]) == :all_day
    end

    test "by month and year" do
      from = "DTSTART;TZID=#{@zone}:20200110T190000"
      assert state([from, "DURATION:PT1H", "RRULE:FREQ=MONTHLY;BYDAY=2FR"]) == :busy
      assert state([from, "DURATION:PT1H", "RRULE:FREQ=MONTHLY;BYDAY=3FR"]) == :free
      assert state([from, "DURATION:PT1H", "RRULE:FREQ=MONTHLY;BYDAY=FR;BYSETPOS=2"]) == :busy
      assert state(["DTSTART;VALUE=DATE:20200212", "RRULE:FREQ=YEARLY;BYMONTH=2"]) == :all_day
    end

    test "days that some months don't have" do
      for rule <- ["FREQ=MONTHLY", "FREQ=MONTHLY;BYMONTHDAY=31"] do
        lines = ["DTSTART;VALUE=DATE:20260131", "RRULE:" <> rule]
        assert state(lines, ~D[2027-03-31]) == :day_entry
        assert state(lines, ~D[2027-03-28]) == :free
        assert state(lines, ~D[2027-04-30]) == :free
      end

      leap = ["DTSTART;VALUE=DATE:20240229", "RRULE:FREQ=YEARLY"]
      assert state(leap, ~D[2028-02-29]) == :day_entry
      assert state(leap, ~D[2027-02-28]) == :free
      assert state(leap, ~D[2027-03-01]) == :free
      last = ["DTSTART;VALUE=DATE:20260131", "RRULE:FREQ=MONTHLY;BYMONTHDAY=-1"]
      assert state(last, ~D[2027-02-28]) == :day_entry
    end

    test "with an end" do
      from = ["DTSTART;TZID=#{@zone}:20270115T190000", "DURATION:PT1H"]
      assert state(from ++ ["RRULE:FREQ=WEEKLY;UNTIL=20270212T180000Z"]) == :busy
      assert state(from ++ ["RRULE:FREQ=WEEKLY;UNTIL=20270212"]) == :busy
      assert state(from ++ ["RRULE:FREQ=WEEKLY;UNTIL=20270211T235959Z"]) == :free
      assert state(from ++ ["RRULE:FREQ=WEEKLY;COUNT=5"]) == :busy
      assert state(from ++ ["RRULE:FREQ=WEEKLY;COUNT=4"]) == :free

      # Without a time zone the end is in the one of the start, here west of UTC.
      york = ["DTSTART;TZID=America/New_York:20270114T200000", "DURATION:PT1H"]
      late = ~N[2027-02-12 02:00:00]
      assert state(york ++ ["RRULE:FREQ=WEEKLY;UNTIL=20270211"], late) == :busy
      assert state(york ++ ["RRULE:FREQ=WEEKLY;UNTIL=20270211T200000"], late) == :busy
      assert state(york ++ ["RRULE:FREQ=WEEKLY;UNTIL=20270211T195959"], late) == :free
      assert state(york ++ ["RRULE:FREQ=WEEKLY;UNTIL=20270210"], late) == :free

      # Midnight here is the evening before in UTC.
      days = ["DTSTART;VALUE=DATE:20270115", "RRULE:FREQ=WEEKLY;UNTIL=20270211T230000Z"]
      assert state(days) == :all_day

      # A date that is left out counts all the same.
      left_out = "EXDATE;TZID=#{@zone}:20270122T190000"
      assert state(from ++ ["RRULE:FREQ=WEEKLY;COUNT=5", left_out]) == :busy
      assert state(from ++ ["RRULE:FREQ=WEEKLY;COUNT=4", left_out]) == :free
    end

    test "dates that are left out or added" do
      assert state(@weekly ++ ["EXDATE;TZID=#{@zone}:20270205T190000,20270212T190000"]) == :free
      assert state(@weekly ++ ["EXDATE:20270212T180000Z"]) == :free
      assert state(@weekly ++ ["EXDATE:20270205T180000Z"]) == :busy

      once = ["DTSTART:20270101T180000Z", "DURATION:PT1H"]
      assert state(once ++ ["RDATE:20270205T180000Z,20270212T180000Z"]) == :busy
      assert state(once ++ ["RDATE;VALUE=PERIOD:20270212T160000Z/PT3H"]) == :busy
      assert state(once ++ ["RDATE;VALUE=PERIOD:20270212T160000Z/20270212T183000Z"]) == :busy
      assert state(once ++ ["RDATE;VALUE=PERIOD:20270212T160000Z/20270212T170000Z"]) == :free
      assert state(["DTSTART;VALUE=DATE:20270101", "RDATE;VALUE=DATE:20270212"]) == :all_day
    end

    test "a date that was moved, also when it stands in another part of the file" do
      moved = [
        "UID:m",
        "RECURRENCE-ID;TZID=#{@zone}:20270212T190000",
        "DTSTART;TZID=#{@zone}:20270213T100000",
        "DTEND;TZID=#{@zone}:20270213T110000"
      ]

      one = calendar([entry(["UID:m" | @weekly]), entry(moved)])
      two = calendar(entry(moved)) ++ calendar(entry(["UID:m" | @weekly]))
      other = calendar([entry(["UID:other" | @weekly]), entry(moved)])
      dates = [option(@date), option(~N[2027-02-13 10:00:00]), option(~N[2027-02-19 19:00:00])]
      states = fn entries -> Enum.map(dates, &compare(entries, dates).options[&1.id]) end

      assert states.(one) == [:free, :busy, :busy]
      assert states.(two) == [:free, :busy, :busy]
      assert states.(other) == [:busy, :busy, :busy]

      cancelled = entry(["STATUS:CANCELLED" | Enum.take(moved, 3)])
      assert states.(calendar([entry(["UID:m" | @weekly]), cancelled])) == [:free, :free, :busy]
    end

    test "a long entry from before the first date" do
      lines = ["DTSTART:20270101T000000Z", "DURATION:P20D", "RRULE:FREQ=MONTHLY"]
      assert state(lines, ~N[2027-06-20 12:00:00]) == :busy
      assert state(lines, ~N[2027-06-22 12:00:00]) == :free
    end
  end

  describe "what can't be read" do
    test "is said and not guessed" do
      from = ["DTSTART:20270101T180000Z", "DURATION:PT1H"]

      for lines <- [
            ["DTSTART;TZID=My Zone:20270212T190000", "DTEND;TZID=My Zone:20270212T200000"],
            ["DTSTART:20270212T990000Z", "DURATION:PT1H"],
            ["DTSTART:20270212T180000Z", "DURATION:1 hour"],
            ["DTSTART:20270212T180000Z", "DURATION:-PT1H"],
            ["DTSTART:20270212T180000Z", "DTEND;VALUE=DATE:20270213"],
            ["DTEND:20270212T190000Z"],
            from ++ ["RRULE:FREQ=HOURLY"],
            from ++ ["RRULE:FREQ=SECONDLY"],
            from ++ ["RRULE:FREQ=OFTEN"],
            from ++ ["RRULE:COUNT=3"],
            from ++ ["RRULE:FREQ=YEARLY;BYYEARDAY=-1"],
            from ++ ["RRULE:FREQ=MONTHLY;BYMONTHDAY=31,-1"],
            from ++ ["RRULE:FREQ=WEEKLY;BYDAY=FR,WE;BYMONTH=9,6,1,4"],
            from ++ ["RRULE:FREQ=YEARLY;BYDAY=2FR"],
            from ++ ["RRULE:FREQ=YEARLY;BYMONTHDAY=12"],
            from ++ ["RRULE:FREQ=YEARLY;BYWEEKNO=6"],
            from ++ ["RRULE:FREQ=YEARLY;BYMONTH=2,3;BYMONTHDAY=12"],
            from ++ ["RRULE:FREQ=WEEKLY;BYDAY=TH,XX"],
            from ++ ["RRULE:FREQ=WEEKLY;BYDAY=TH;BYDAY=FR"],
            from ++ ["RRULE:FREQ=WEEKLY;BYDAY=1FR"],
            from ++ ["RRULE:FREQ=WEEKLY;BYDAY="],
            from ++ ["RRULE:FREQ=WEEKLY;INTERVAL=0"],
            from ++ ["RRULE:FREQ=WEEKLY;UNTIL=2027"],
            from ++ ["RRULE:FREQ=WEEKLY;UNTIL=20271301"],
            from ++ ["RRULE:FREQ=MONTHLY;BYMONTHDAY=32"],
            from ++ ["RRULE:"],
            ["DTSTART:20270212T180000Z", "DTEND:20270212T170000Z"],
            ["DTSTART:20270212T190000Z", "DTEND:20260212T170000Z"],
            ["DTSTART;VALUE=DATE:20270212", "DTEND;VALUE=DATE:20270211"],
            from ++ ["RRULE:FREQ=WEEKLY;BYDAY=-"],
            from ++ ["RRULE:FREQ=DAILY;COUNT=99999999999999999999"],
            from ++ ["RRULE:FREQ=DAILY;SKIP=FORWARD"],
            from ++ ["RECURRENCE-ID;RANGE=THISANDFUTURE:20270101T180000Z"]
          ] do
        assert {lines, state(lines)} == {lines, :unknown}
      end
    end

    test "free and busy times next to the entries, or a damaged time zone" do
      busy = ["BEGIN:VFREEBUSY", "FREEBUSY:20270212T180000Z/PT1H", "END:VFREEBUSY"]
      far = ["DTSTART:20200212T180000Z", "DURATION:PT1H"]
      assert state(far, @date, busy) == :unknown
      assert state(["DTSTART:20270212T190000"], @date, ["X-WR-TIMEZONE:"]) == :unknown
    end

    test "spoils only the dates around it" do
      old = ["DTSTART;TZID=My Zone:20200103T190000", "DTEND;TZID=My Zone:20200103T200000"]
      assert state(old) == :free
      assert state(old, ~N[2020-01-04 12:00:00]) == :unknown
      assert state(old ++ ["RRULE:FREQ=WEEKLY"]) == :unknown
      later = ["DTSTART;TZID=My Zone:20280103T190000", "RRULE:FREQ=WEEKLY"]
      assert state(later) == :free
    end

    test "is less than an entry that is there for certain" do
      odd = entry(["DTSTART;TZID=My Zone:20270212T190000", "DURATION:PT1H"])
      clear = entry(["DTSTART:20270212T180000Z", "DTEND:20270212T190000Z"])
      assert [:busy] = Map.values(compare(calendar([odd, clear]), [option(@date)]).options)
    end
  end

  test "says when there is nothing at all on these days" do
    dates = [option(@date), option(~N[2027-02-15 19:00:00])]
    empty? = fn lines -> compare(calendar(entry(lines)), dates).empty? end

    assert compare([], dates) == %{
             options: Map.new(dates, &{&1.id, :free}),
             empty?: true
           }

    assert empty?.(["DTSTART:20270213T080000Z", "DURATION:PT1H"])
    refute empty?.(["DTSTART:20270212T080000Z", "DURATION:PT1H"])
    refute empty?.(["DTSTART:20270212T080000Z", "DURATION:PT1H", "TRANSP:TRANSPARENT"])
    refute empty?.(["DTSTART;TZID=My Zone:20270212T190000"])
  end

  test "a date without an end counts as one hour" do
    date = %{option(@date) | ends_at: nil}
    assert state(["DTSTART:20270212T185900Z", "DURATION:PT1H"], date) == :busy
    assert state(["DTSTART:20270212T190000Z", "DURATION:PT1H"], date) == :free
  end

  test "endless rules, many entries and old series don't take long" do
    dates =
      for day <- 1..28, do: option(NaiveDateTime.new!(Date.new!(2027, 2, day), ~T[19:00:00]))

    single = entry(["UID:a", "DTSTART;TZID=#{@zone}:20260115T190000", "DURATION:PT1H"])
    old = entry(["DTSTART;TZID=#{@zone}:20100103T190000", "DURATION:PT1H", "RRULE:FREQ=DAILY"])
    never = entry(["DTSTART:20200101T180000Z", "RRULE:FREQ=MONTHLY;BYMONTH=2;BYMONTHDAY=30"])
    counted = entry(["DTSTART:19700101T180000Z", "RRULE:FREQ=DAILY;COUNT=9999999"])

    for {name, entries} <- [
          single: List.duplicate(single, 15_000),
          old: List.duplicate(old, 500),
          never: List.duplicate(never, 20),
          counted: List.duplicate(counted, 50)
        ] do
      entries = calendar(entries)
      {time, _} = :timer.tc(fn -> compare(entries, dates) end, :millisecond)
      if System.get_env("SHOW_TIMES"), do: IO.puts("#{name} #{time} ms")
      assert time < 4_000, "#{name} took #{time} ms"
    end
  end

  test "old series don't use up the count of occurrences" do
    old = ["DTSTART;TZID=#{@zone}:20100103T080000", "DURATION:PT1H", "RRULE:FREQ=DAILY"]
    entries = calendar(List.duplicate(entry(old), 500))
    dates = [option(@date), option(~N[2027-02-12 08:00:00])]
    assert dates |> Enum.map(&compare(entries, dates).options[&1.id]) == [:free, :busy]
  end

  test "stops counting occurrences and says so" do
    counted = entry(["DTSTART:19700101T180000Z", "RRULE:FREQ=DAILY;COUNT=9999999"])
    entries = calendar(List.duplicate(counted, 5))
    assert %{options: options} = compare(entries, [option(~N[2027-02-12 10:00:00])])
    assert Map.values(options) == [:unknown]
  end

  test "the log says nothing about the calendar" do
    lines = ["DTSTART:20200101T180000Z", "RRULE:FREQ=MONTHLY;BYMONTH=2;BYMONTHDAY=30"]
    assert capture_log(fn -> assert state(lines) == :free end) == ""
    assert Logger.get_process_level(self()) == nil
  end
end
