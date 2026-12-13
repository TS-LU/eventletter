defmodule Keila.ExportHelpers do
  @moduledoc "Sets the level of exports of the instance for one test."

  import ExUnit.Callbacks, only: [on_exit: 1]

  def instance_exports(level) do
    before = Application.get_env(:keila, Keila.Exports)
    Application.put_env(:keila, Keila.Exports, level: level)
    on_exit(fn -> Application.put_env(:keila, Keila.Exports, before || []) end)
    :ok
  end
end
