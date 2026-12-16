defmodule Keila.CronOffsetTest do
  use ExUnit.Case, async: true

  alias Keila.CronOffset

  defp shifted(expression, minutes) do
    [{result, Worker}] = CronOffset.shift([{expression, Worker}], minutes)
    result
  end

  test "shifts every form" do
    assert shifted("* * * * *", 17) == "* * * * *"
    assert shifted("*/15 * * * *", 17) == "2,17,32,47 * * * *"
    assert shifted("*/15 * * * *", 30) == "0,15,30,45 * * * *"
    assert shifted("7 * * * *", 17) == "24 * * * *"
    assert shifted("7 * * * *", 60) == "7 * * * *"
    assert shifted("20 3 * * *", 90) == "50 4 * * *"
    assert shifted("45 23 * * *", 30) == "15 0 * * *"
    assert shifted("0 0 * * *", 1439) == "59 23 * * *"
  end

  test "keeps the options of an entry" do
    assert [{"1 1 * * *", Worker, [queue: :system]}] =
             CronOffset.shift([{"0 1 * * *", Worker, [queue: :system]}], 1)
  end

  test "0 changes nothing" do
    config = Application.get_env(:keila, Oban)

    assert CronOffset.apply_to(config, 0) == config
    assert CronOffset.parse!(nil) == 0
    assert CronOffset.parse!("") == 0
  end

  test "reads whole numbers from 0 to 1439" do
    assert CronOffset.parse!("0") == 0
    assert CronOffset.parse!("1439") == 1439

    for value <- ["1440", "-1", "abc", "1.5", "10 ", " "] do
      assert_raise ArgumentError, ~r/CRON_OFFSET_MINUTES/, fn -> CronOffset.parse!(value) end
    end
  end

  test "refuses forms it would have to guess" do
    for expression <- [
          "0 3 * * 1",
          "0 3 1 * *",
          "0,30 * * * *",
          "0 */2 * * *",
          "*/7 * * * *",
          "@daily"
        ] do
      assert_raise ArgumentError, fn -> shifted(expression, 5) end
    end
  end

  test "can shift the configured crontab" do
    # The test environment runs without cron jobs, so the file is read itself.
    config = Config.Reader.read!("config/config.exs", env: :prod, target: :host)
    plugins = config[:keila][Oban][:plugins]
    assert {Oban.Cron, options} = List.keyfind(plugins, Oban.Cron, 0)

    shifted = CronOffset.shift(options[:crontab], 17)

    assert length(shifted) == length(options[:crontab])

    assert Enum.all?(shifted, fn entry ->
             match?({:ok, _}, Oban.Cron.Expression.parse(elem(entry, 0)))
           end)

    assert [{Oban.Cron, changed}] =
             config[:keila][Oban]
             |> CronOffset.apply_to(17)
             |> Keyword.fetch!(:plugins)
             |> Enum.filter(&match?({Oban.Cron, _}, &1))

    assert changed[:crontab] == shifted
  end
end
