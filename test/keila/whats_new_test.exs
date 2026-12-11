defmodule Keila.WhatsNewTest do
  use Keila.DataCase, async: false
  alias Keila.{Repo, WhatsNew}
  alias Keila.WhatsNew.SeenVersion

  setup do
    Application.put_env(:keila, WhatsNew, version: "0.3.8")
    on_exit(fn -> Application.delete_env(:keila, WhatsNew) end)
    %{user: insert!(:user)}
  end

  test "a user who has seen no version gets no window and the version is remembered", %{
    user: user
  } do
    assert WhatsNew.pending(user.id, "en") == nil
    assert Repo.get_by(SeenVersion, user_id: user.id, version: "0.3.8")
  end

  test "a user who saw an older version gets the notes once", %{user: user} do
    WhatsNew.mark_seen(user.id, "0.3.7")

    assert %{version: "0.3.8", html: html} = WhatsNew.pending(user.id, "de")
    assert html =~ "Fasse Kampagnen"

    WhatsNew.mark_seen(user.id, "0.3.8")
    WhatsNew.mark_seen(user.id, "0.3.8")
    assert WhatsNew.pending(user.id, "de") == nil
  end

  test "a version without notes shows no window", %{user: user} do
    WhatsNew.mark_seen(user.id, "0.3.7")
    Application.put_env(:keila, WhatsNew, version: "9.9.9")
    assert WhatsNew.pending(user.id, "en") == nil
  end

  test "languages fall back to German for Luxembourgish and to English otherwise" do
    assert WhatsNew.entry("0.3.8", "lb").html =~ "Fasse Kampagnen"
    assert WhatsNew.entry("0.3.8", "es").html =~ "collect campaigns"
    assert WhatsNew.entry("0.3.8", "../x").html =~ "collect campaigns"
    assert WhatsNew.entry("../0.3.8", "en") == nil
  end

  test "the list is sorted newest first" do
    versions = WhatsNew.list("en") |> Enum.map(& &1.version)
    assert "0.3.8" in versions
    assert versions == Enum.sort(versions, &(Version.compare(&1, &2) == :gt))
  end

  describe "note files" do
    @dir Path.join(:code.priv_dir(:keila), "whats_new")

    test "every version has English notes and three to six points" do
      files = File.ls!(@dir)

      for file <- files do
        assert [_, version, _lang] = Regex.run(~r/^(\d+\.\d+\.\d+)\.([a-z]{2})\.md$/, file)
        assert "#{version}.en.md" in files

        points =
          @dir
          |> Path.join(file)
          |> File.read!()
          |> String.split("\n")
          |> Enum.count(&(&1 =~ ~r/^- /))

        assert points in 3..6, "#{file} has #{points} points"
      end
    end

    test "notes link only to the public repository" do
      for file <- File.ls!(@dir) do
        text = File.read!(Path.join(@dir, file))

        for [url] <- Regex.scan(~r{https?://[^\s)>\]]+}, text) do
          assert String.starts_with?(url, "https://github.com/TS-LU/eventletter"),
                 "#{file} links to #{url}"
        end
      end
    end
  end
end
