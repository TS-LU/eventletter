defmodule KeilaWeb.ThemeColorsTest do
  @moduledoc """
  ADR 0004: layouts and public pages must use the theme's CSS properties,
  not hard-coded brand colours.
  """
  use ExUnit.Case, async: true

  @themed_templates [
    "lib/keila_web/templates/layout",
    "lib/keila_web/templates/public_form_layout",
    "lib/keila_web/templates/public_event_layout",
    "lib/keila_web/templates/public_form",
    "lib/keila_web/templates/public_event",
    "lib/keila_web/templates/error",
    "lib/keila_web/templates/theme"
  ]

  test "themed templates contain no hard-coded colours" do
    for dir <- @themed_templates, path <- Path.wildcard(Path.join(dir, "**/*.heex")) do
      content = File.read!(path)

      refute Regex.match?(~r/#[0-9a-fA-F]{6}\b|#[0-9a-fA-F]{3}\b/, content),
             "#{path} contains a hard-coded colour"
    end
  end

  test "the stylesheet maps the accent palette to CSS properties" do
    config = File.read!("assets/tailwind.config.js")
    assert config =~ "emerald: Object.fromEntries"
    assert config =~ "rgb(var(--accent-${shade}) / <alpha-value>)"

    styles = File.read!("assets/css/styles.scss")
    assert styles =~ "font-family: var(--font-body);"
  end
end
