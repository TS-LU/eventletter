defmodule Mix.Tasks.Eventletter.Gettext.Check do
  @shortdoc "Fails if a text of the code is missing from the gettext templates"
  @moduledoc """
  Fails if the code uses a text that is missing from the templates in
  `priv/gettext`. Such a text never reaches the catalogs and stays English.

      mix eventletter.gettext.check

  Unlike `mix gettext.extract --check-up-to-date` it ignores moved lines and
  entries that are no longer used. The templates are left as they were; run
  `mix gettext.extract` to update them.
  """
  use Mix.Task

  @templates "priv/gettext/*.pot"

  @impl true
  def run(_args) do
    committed = read_templates()

    missing =
      try do
        # In a process of its own, as extracting recompiles the whole project
        if Mix.shell().cmd("mix gettext.extract") != 0,
          do: Mix.raise("mix gettext.extract failed")

        missing(committed, read_templates())
      after
        restore(committed)
      end

    if missing == [] do
      Mix.shell().info("The templates hold every text of the code.")
    else
      Mix.raise("""
      Texts of the code that are missing from the templates:

      #{Enum.join(missing, "\n")}

      Run `mix gettext.extract` and add the translations.
      """)
    end
  end

  defp read_templates do
    Map.new(Path.wildcard(@templates), &{&1, File.read!(&1)})
  end

  defp missing(committed, extracted) do
    for {path, contents} <- Enum.sort(extracted),
        known = MapSet.new(texts(Map.get(committed, path, ""))),
        {_context, text} = key <- texts(contents),
        not MapSet.member?(known, key) do
      "  #{Path.basename(path, ".pot")}: #{inspect(text)}"
    end
  end

  defp texts(contents) do
    for %{msgctxt: context, msgid: id} <- Expo.PO.parse_string!(contents).messages do
      {context && IO.iodata_to_binary(context), IO.iodata_to_binary(id)}
    end
  end

  defp restore(committed) do
    Enum.each(Path.wildcard(@templates) -- Map.keys(committed), &File.rm!/1)
    Enum.each(committed, fn {path, contents} -> File.write!(path, contents) end)
  end
end
