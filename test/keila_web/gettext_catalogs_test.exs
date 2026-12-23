defmodule KeilaWeb.GettextCatalogsTest do
  @moduledoc """
  Every text of the templates in `priv/gettext` needs a translation in the
  maintained languages. That the templates hold every text of the code is
  checked by `mix eventletter.gettext.check`.
  """
  use ExUnit.Case, async: true

  @locales ~w(de fr lb)

  test "the catalogs translate every text of the templates" do
    dir = Application.app_dir(:keila, "priv/gettext")
    templates = Path.wildcard(Path.join(dir, "*.pot"))
    assert templates != []

    missing =
      for template <- templates,
          domain = Path.basename(template, ".pot"),
          locale <- @locales,
          translated = translated(Path.join([dir, locale, "LC_MESSAGES", "#{domain}.po"])),
          message <- messages(template),
          not MapSet.member?(translated, key(message)) do
        "#{locale}/#{domain}: #{inspect(elem(key(message), 1))}"
      end

    assert missing == [], "Texts without a translation:\n" <> Enum.join(missing, "\n")
  end

  defp messages(path), do: Expo.PO.parse_file!(path).messages

  defp translated(path) do
    if File.exists?(path) do
      for message <- messages(path), filled?(message), into: MapSet.new(), do: key(message)
    else
      MapSet.new()
    end
  end

  defp key(%{msgctxt: context, msgid: id}),
    do: {context && IO.iodata_to_binary(context), IO.iodata_to_binary(id)}

  defp filled?(%Expo.Message.Singular{msgstr: text}), do: IO.iodata_to_binary(text) != ""

  defp filled?(%Expo.Message.Plural{msgstr: forms}),
    do: Enum.all?(forms, fn {_index, text} -> IO.iodata_to_binary(text) != "" end)
end
