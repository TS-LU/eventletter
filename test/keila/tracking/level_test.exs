defmodule Keila.Tracking.LevelTest do
  use ExUnit.Case, async: true

  alias Keila.Tracking.Level

  test "no message is measured until counting and consent are built" do
    for level <- [:off, :counted, :personal] do
      campaign = %Keila.Mailings.Campaign{settings: %{tracking: level, do_not_track: false}}
      assert Level.for_message(campaign, %Keila.Mailings.Message{}) == :off
    end
  end
end
