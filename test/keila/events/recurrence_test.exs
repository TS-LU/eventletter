defmodule Keila.Events.RecurrenceTest do
  use ExUnit.Case, async: true

  alias Keila.Events.{Recurrence, Series}

  defp series(attrs) do
    struct!(%Series{interval: 1, skipped_dates: []}, attrs)
  end

  test "weekly with interval" do
    s = series(frequency: :weekly, interval: 2, first_date: ~D[2027-01-04])

    assert Recurrence.dates(s, ~D[2027-02-15]) ==
             [~D[2027-01-04], ~D[2027-01-18], ~D[2027-02-01], ~D[2027-02-15]]
  end

  test "monthly by day leaves out months without that day" do
    s = series(frequency: :monthly_day, first_date: ~D[2027-01-31])

    assert Recurrence.dates(s, ~D[2027-06-30]) ==
             [~D[2027-01-31], ~D[2027-03-31], ~D[2027-05-31]]
  end

  test "monthly on the n-th weekday" do
    # Second Tuesday
    s = series(frequency: :monthly_weekday, first_date: ~D[2027-01-12], weekday_ordinal: 2)

    assert Recurrence.dates(s, ~D[2027-04-30]) ==
             [~D[2027-01-12], ~D[2027-02-09], ~D[2027-03-09], ~D[2027-04-13]]
  end

  test "monthly on the last weekday, also in months with a fifth one" do
    # Last Monday: 31 May 2027 is a fifth Monday, 28 June 2027 a fourth one
    s = series(frequency: :monthly_weekday, first_date: ~D[2027-05-31], weekday_ordinal: -1)

    assert Recurrence.dates(s, ~D[2027-08-31]) ==
             [~D[2027-05-31], ~D[2027-06-28], ~D[2027-07-26], ~D[2027-08-30]]
  end

  test "default ordinal: the 5th weekday of a month is the last one" do
    assert Recurrence.weekday_ordinal(~D[2027-05-31]) == -1
    assert Recurrence.weekday_ordinal(~D[2027-05-24]) == 4
    assert Recurrence.weekday_ordinal(~D[2027-05-03]) == 1
  end

  test "yearly on 29 February only in leap years" do
    s = series(frequency: :yearly, first_date: ~D[2028-02-29])
    assert Recurrence.dates(s, ~D[2036-12-31]) == [~D[2028-02-29], ~D[2032-02-29], ~D[2036-02-29]]
  end

  test "end by date or by count" do
    s = series(frequency: :weekly, first_date: ~D[2027-01-04], until: ~D[2027-01-20])
    assert Recurrence.dates(s, ~D[2027-12-31]) == [~D[2027-01-04], ~D[2027-01-11], ~D[2027-01-18]]

    s = series(frequency: :monthly_day, first_date: ~D[2027-01-31], count: 3)

    assert Recurrence.dates(s, ~D[2030-01-01]) ==
             [~D[2027-01-31], ~D[2027-03-31], ~D[2027-05-31]]
  end
end
