defmodule Keila.ThemesTest do
  # Not async: some tests change the instance theme in the application env.
  use Keila.DataCase, async: false

  alias Keila.Themes
  alias Keila.Themes.Color

  @png <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13>>
  @svg ~s(<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"></svg>)

  setup do
    previous = Application.get_env(:keila, Themes)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:keila, Themes, previous),
        else: Application.delete_env(:keila, Themes)
    end)

    Application.delete_env(:keila, Themes)

    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  test "the earlier spelling of the default name still shows the default brand" do
    assert Themes.default_brand?(%Themes.Theme{name: "EventLetter"})
    assert Themes.default_brand?(%Themes.Theme{name: "Eventletter"})
    refute Themes.default_brand?(%Themes.Theme{name: "Example Club"})
  end

  test "without settings, the neutral defaults keep the previous look", %{project: project} do
    theme = Themes.get_theme(project.id)
    assert theme.name == "EventLetter"
    assert theme.logo_url == nil

    css = Themes.css_variables(theme)
    # Tailwind's emerald-500 and emerald-700
    assert css =~ "--accent-500: 16 185 129"
    assert css =~ "--accent-700: 4 120 87"
    assert css =~ "--accent-text: 255 255 255"
    assert css =~ ~s(--font-body: "Inter var")
  end

  test "project settings override instance settings, which override defaults",
       %{project: project} do
    Application.put_env(:keila, Themes,
      name: "Instance",
      accent_color: "#1ec8dc",
      accent_dark_color: "#1482a0",
      accent_text_color: "#111517",
      body_font: "humanist"
    )

    instance = Themes.get_theme(nil)
    assert instance.name == "Instance"
    assert Themes.css_variables(instance) =~ "--accent-500: 30 200 220"
    assert Themes.css_variables(instance) =~ "--accent-700: 20 130 160"

    assert {:ok, _} =
             Themes.update_project_settings(project.id, %{
               "name" => "Project",
               "heading_font" => "serif"
             })

    theme = Themes.get_theme(project.id)
    assert theme.name == "Project"
    assert theme.accent_color == "#1ec8dc"
    assert theme.heading_font == "serif"
    assert theme.body_font == "humanist"
  end

  test "invalid instance values are ignored" do
    Application.put_env(:keila, Themes, accent_color: "red", body_font: "comic")
    theme = Themes.get_theme(nil)
    assert theme.accent_color == "#10b981"
    assert theme.body_font == "inter"
  end

  test "a custom accent without a dark accent gets a darkened one", %{project: project} do
    {:ok, _} = Themes.update_project_settings(project.id, %{"accent_color" => "#3366CC"})
    theme = Themes.get_theme(project.id)
    assert theme.accent_color == "#3366cc"
    assert theme.accent_dark_color == "#214285"
  end

  test "the dark accent of the instance does not override a project's own accent",
       %{project: project} do
    Application.put_env(:keila, Themes, accent_color: "#1ec8dc", accent_dark_color: "#1482a0")
    {:ok, _} = Themes.update_project_settings(project.id, %{"accent_color" => "#3366cc"})

    assert Themes.get_theme(project.id).accent_dark_color == "#214285"
  end

  test "buttons get a text colour that can be read on the accent colour", %{project: project} do
    # White has 2.5:1 on the default emerald, so a dark shade is used
    assert Themes.get_theme(project.id).accent_on_color == "#03251a"
    assert Themes.css_variables(Themes.get_theme(project.id)) =~ "--accent-on-500: 3 37 26"

    {:ok, _} = Themes.update_project_settings(project.id, %{"accent_color" => "#1d4ed8"})
    assert Themes.get_theme(project.id).accent_on_color == "#ffffff"

    assert {:error, changeset} =
             Themes.update_project_settings(project.id, %{"accent_text_color" => "#3b82f6"})

    assert {message, _} = changeset.errors[:accent_text_color]
    assert message =~ "accent colour"
  end

  test "button text remains readable when hovering or pressing", %{project: project} do
    {:ok, _} =
      Themes.update_project_settings(project.id, %{
        "accent_color" => "#ffffff",
        "accent_dark_color" => "#000000",
        "accent_text_color" => "#767676"
      })

    for theme <- [Themes.get_theme(nil), Themes.get_theme(project.id)],
        shade <- ~w(400 500 600) do
      css = Themes.css_variables(theme)
      [_, r, g, b] = Regex.run(~r/--accent-on-#{shade}: (\d+) (\d+) (\d+)/, css)
      text = {String.to_integer(r), String.to_integer(g), String.to_integer(b)}
      {:ok, background} = Color.parse(Themes.palette(theme)[shade])
      assert Color.contrast(text, background) >= Themes.min_text_contrast()
    end
  end

  test "colours must be #rrggbb and keep enough contrast", %{project: project} do
    assert {:error, changeset} =
             Themes.update_project_settings(project.id, %{"accent_color" => "blue"})

    assert changeset.errors[:accent_color]

    assert {:error, changeset} =
             Themes.update_project_settings(project.id, %{
               "accent_dark_color" => "#eeeeee",
               "accent_text_color" => "#ffffff"
             })

    assert {message, _} = changeset.errors[:accent_text_color]
    assert message =~ "too little contrast"
    assert changeset.errors[:accent_dark_color]
  end

  test "fonts must be from the list", %{project: project} do
    assert {:error, changeset} =
             Themes.update_project_settings(project.id, %{"body_font" => "url(evil)"})

    assert changeset.errors[:body_font]
  end

  test "logos are checked by content and size", %{project: project} do
    assert {:ok, _} = Themes.put_project_logo(project.id, @png)
    assert {@png, "image/png"} = Themes.get_project_logo(project.id)
    assert "/theme/projects/" <> _ = Themes.get_theme(project.id).logo_url

    assert {:ok, _} = Themes.put_project_logo(project.id, @svg)
    assert {_, "image/svg+xml"} = Themes.get_project_logo(project.id)

    assert {:error, :invalid_type} = Themes.put_project_logo(project.id, "GIF89a...")

    assert {:error, :too_large} =
             Themes.put_project_logo(project.id, @png <> :binary.copy("0", 500_000))

    :ok = Themes.delete_project_logo(project.id)
    assert nil == Themes.get_project_logo(project.id)
    assert nil == Themes.get_theme(project.id).logo_url
  end

  test "instance font files produce @font-face rules" do
    path = Path.join(System.tmp_dir!(), "theme-font-#{System.unique_integer([:positive])}.woff2")
    File.write!(path, "wOF2" <> "data")
    on_exit(fn -> File.rm(path) end)

    Application.put_env(:keila, Themes, heading_font_file: path, heading_font: "custom-heading")
    theme = Themes.get_theme(nil)

    assert Themes.font_face_css(theme) =~ ~s(font-family: "EventletterHeading")
    assert Themes.font_face_css(theme) =~ "/theme/fonts/heading.woff2"
    assert Themes.css_variables(theme) =~ ~s(--font-heading: "EventletterHeading")
    assert Themes.get_instance_font(:heading) == "wOF2data"
    assert Themes.get_instance_font(:body) == nil
  end

  test "the instance logo for dark mode comes only next to the instance logo", %{project: project} do
    dir = Path.join(System.tmp_dir!(), "theme-logo-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)
    svg = ~s|<svg xmlns="http://www.w3.org/2000/svg"></svg>|
    File.write!(Path.join(dir, "light.svg"), svg)
    File.write!(Path.join(dir, "dark.svg"), svg)

    Application.put_env(:keila, Themes, logo_file: Path.join(dir, "light.svg"))
    assert %{logo_url: "/theme/logo", logo_dark_url: nil} = Themes.get_theme(nil)

    Application.put_env(:keila, Themes,
      logo_file: Path.join(dir, "light.svg"),
      logo_dark_file: Path.join(dir, "dark.svg")
    )

    assert %{logo_url: "/theme/logo", logo_dark_url: "/theme/logo-dark"} = Themes.get_theme(nil)
    assert {^svg, "image/svg+xml"} = Themes.get_instance_logo_dark()

    # A project with its own logo keeps it in both modes.
    {:ok, _} = Themes.put_project_logo(project.id, @svg)
    assert %{logo_url: "/theme/projects/" <> _, logo_dark_url: nil} = Themes.get_theme(project.id)

    # A project without its own logo takes both instance logos.
    :ok = Themes.delete_project_logo(project.id)
    assert %{logo_dark_url: "/theme/logo-dark"} = Themes.get_theme(project.id)

    # Without an instance logo, a dark logo alone is not shown.
    Application.put_env(:keila, Themes, logo_dark_file: Path.join(dir, "dark.svg"))
    assert %{logo_url: nil, logo_dark_url: nil} = Themes.get_theme(nil)
  end

  test "contrast ratio follows WCAG" do
    {:ok, black} = Color.parse("#000000")
    {:ok, white} = Color.parse("#FFFFFF")
    assert_in_delta Color.contrast(black, white), 21.0, 0.01
    assert_in_delta Color.contrast(white, white), 1.0, 0.01
  end

  describe "accent colour as text in the light appearance" do
    test "can be read on white for every accent colour" do
      for accent <- ["#1ec8dc", "#ffee00", "#ffffff", "#10b981", "#1e3a8a"] do
        theme = %{Themes.get_theme() | accent_color: accent}

        [_, r, g, b] =
          Regex.run(~r/--accent-ink-light: (\d+) (\d+) (\d+)/, Themes.css_variables(theme))

        ink = {String.to_integer(r), String.to_integer(g), String.to_integer(b)}
        assert Color.contrast(ink, {255, 255, 255}) >= 4.5, accent
      end
    end
  end
end
