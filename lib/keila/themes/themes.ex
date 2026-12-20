defmodule Keila.Themes do
  @moduledoc """
  Logo, colours, fonts and display name of the interface and public pages
  (ADR 0004).

  A theme is resolved in three steps: the project's settings
  (`Keila.Themes.ThemeSettings`), then the instance values set by the
  operator (`config :keila, Keila.Themes`, from environment variables), then
  the neutral defaults. Without any settings, pages look as before.

  Colours and fonts are applied as CSS custom properties (see
  `css_variables/1`). The stylesheet maps Tailwind's `emerald` palette to
  these properties, so every accent in the interface follows the theme.
  Emails are not themed, except the system emails (`Keila.SystemMail`), which
  use the name and the colours of the instance theme.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Themes.{Color, ThemeSettings}

  defmodule Theme do
    @moduledoc "A fully resolved theme."
    defstruct [
      :project_id,
      :name,
      :accent_color,
      :accent_dark_color,
      :accent_text_color,
      :accent_on_color,
      :heading_font,
      :body_font,
      :logo_url,
      :logo_dark_url,
      :heading_font_url,
      :body_font_url
    ]

    @type t :: %__MODULE__{}
  end

  @default_name "EventLetter"
  # Saved themes may still carry the earlier spelling of the default name
  @former_default_name "Eventletter"

  # Tailwind's emerald palette: the look of an instance without a theme.
  @default_palette %{
    "50" => "#ecfdf5",
    "100" => "#d1fae5",
    "200" => "#a7f3d0",
    "300" => "#6ee7b7",
    "400" => "#34d399",
    "500" => "#10b981",
    "600" => "#059669",
    "700" => "#047857",
    "800" => "#065f46",
    "900" => "#064e3b",
    "950" => "#022c22"
  }

  @defaults %{
    accent_color: "#10b981",
    accent_dark_color: "#047857",
    accent_text_color: "#ffffff",
    heading_font: "inter",
    body_font: "inter"
  }

  @fonts [
    {"inter", "Inter", ~s("Inter var", "Inter", ui-sans-serif, system-ui, sans-serif)},
    {"system-sans", "System sans-serif",
     ~s(system-ui, -apple-system, "Segoe UI", Roboto, Helvetica, Arial, sans-serif)},
    {"humanist", "Humanist sans-serif",
     ~s(Seravek, "Gill Sans Nova", Ubuntu, Calibri, "DejaVu Sans", sans-serif)},
    {"serif", "Serif", ~s(Charter, "Bitstream Charter", "Sitka Text", Cambria, Georgia, serif)},
    {"custom-heading", "Instance font for headings",
     ~s("EventletterHeading", Georgia, "Times New Roman", serif)},
    {"custom-body", "Instance font for text",
     ~s("EventletterBody", system-ui, Helvetica, Arial, sans-serif)}
  ]

  # Minimum contrast: WCAG AA for large text and interface components.
  @min_contrast 3.0
  # Text on a filled button: WCAG AA for text.
  @min_text_contrast 4.5
  # The lightest dark surface of the interface (--el-surface-2)
  @dark_surface {28, 38, 54}

  @doc "Keys of the selectable fonts."
  @spec font_keys() :: [String.t()]
  def font_keys, do: Enum.map(@fonts, &elem(&1, 0))

  @doc "Selectable fonts as `{label, key}`."
  @spec font_options() :: [{String.t(), String.t()}]
  def font_options, do: Enum.map(@fonts, fn {key, label, _stack} -> {label, key} end)

  @doc "The minimum contrast ratio checked when settings are saved."
  def min_contrast, do: @min_contrast

  @doc "The minimum contrast of an own text colour on the accent colour."
  def min_text_contrast, do: @min_text_contrast

  # ---------------------------------------------------------------------------
  # Resolving
  # ---------------------------------------------------------------------------

  @doc """
  Returns the theme for a project, or the instance theme for `nil`.
  """
  @spec get_theme(Keila.Projects.Project.id() | nil) :: Theme.t()
  def get_theme(project_id \\ nil) do
    settings = if project_id, do: get_project_settings(project_id)
    resolve(settings, project_id)
  end

  @doc "Resolves the theme for unsaved settings, for the preview on the settings page."
  @spec preview_theme(Keila.Projects.Project.id(), ThemeSettings.t()) :: Theme.t()
  def preview_theme(project_id, %ThemeSettings{} = settings), do: resolve(settings, project_id)

  defp resolve(settings, project_id) do
    instance = instance_config()

    pick = fn key ->
      project_value = settings && Map.get(settings, key)
      project_value || Keyword.get(instance, key) || Map.get(@defaults, key)
    end

    accent = pick.(:accent_color)

    # Without an explicit dark accent, a custom accent gets a darkened one. The
    # dark accent of the instance does not belong to a project's own accent.
    dark =
      cond do
        settings && settings.accent_dark_color -> settings.accent_dark_color
        settings && settings.accent_color -> derived_dark(accent)
        true -> Keyword.get(instance, :accent_dark_color) || derived_dark(accent)
      end

    %Theme{
      project_id: project_id,
      name: pick.(:name) || @default_name,
      accent_color: accent,
      accent_dark_color: dark,
      accent_text_color: pick.(:accent_text_color),
      accent_on_color: on_color(accent, settings, instance),
      heading_font: pick.(:heading_font),
      body_font: pick.(:body_font),
      logo_url: logo_url(settings, project_id, instance),
      logo_dark_url: logo_dark_url(settings, instance),
      heading_font_url: if(instance[:heading_font_file], do: "/theme/fonts/heading.woff2"),
      body_font_url: if(instance[:body_font_file], do: "/theme/fonts/body.woff2")
    }
  end

  # The text on a surface in the accent colour: the text colour that is set if
  # it can be read there, otherwise white or a dark shade of the accent.
  defp on_color(accent, settings, instance) do
    {:ok, background} = Color.parse(accent)
    set = (settings && settings.accent_text_color) || Keyword.get(instance, :accent_text_color)

    with true <- is_binary(set),
         {:ok, rgb} <- Color.parse(set),
         true <- Color.contrast(rgb, background) >= @min_text_contrast do
      set
    else
      _ -> readable_on(background)
    end
  end

  defp readable_on(background) do
    best =
      [{255, 255, 255}, Color.mix(background, {0, 0, 0}, 0.8)]
      |> Enum.max_by(&Color.contrast(&1, background))

    if Color.contrast(best, background) >= @min_text_contrast,
      do: Color.to_hex(best),
      else: "#000000"
  end

  # The accent as colour of text and marks on the dark surfaces: lightened until
  # it has the contrast for text.
  defp ink(accent) do
    {:ok, rgb} = Color.parse(accent)

    Enum.reduce_while(0..10, "#ffffff", fn step, fallback ->
      mixed = Color.mix(rgb, {255, 255, 255}, step / 10)

      if Color.contrast(mixed, @dark_surface) >= @min_text_contrast,
        do: {:halt, Color.to_hex(mixed)},
        else: {:cont, fallback}
    end)
  end

  # The accent colour as text in the light appearance: darkened until it can be
  # read on white and on the tint of the marked menu entry.
  defp light_ink(accent) do
    {:ok, rgb} = Color.parse(accent)
    white = {255, 255, 255}
    tint = Color.mix(white, rgb, 0.12)

    Enum.reduce_while(0..20, "#000000", fn step, fallback ->
      mixed = Color.mix(rgb, {0, 0, 0}, step / 20)

      if Color.contrast(mixed, white) >= @min_text_contrast and
           Color.contrast(mixed, tint) >= @min_text_contrast,
         do: {:halt, Color.to_hex(mixed)},
         else: {:cont, fallback}
    end)
  end

  defp derived_dark(accent) when accent == @defaults.accent_color, do: @defaults.accent_dark_color

  defp derived_dark(accent) do
    {:ok, rgb} = Color.parse(accent)
    rgb |> Color.mix({0, 0, 0}, 0.35) |> Color.to_hex()
  end

  defp logo_url(%ThemeSettings{logo_content_type: type} = settings, project_id, _instance)
       when is_binary(type) do
    version = settings.updated_at && settings.updated_at |> to_string() |> :erlang.phash2()
    "/theme/projects/#{project_id}/logo?v=#{version}"
  end

  defp logo_url(_settings, _project_id, instance) do
    if instance[:logo_file], do: "/theme/logo"
  end

  # Eventletter: a logo for dark mode exists only next to the instance logo; a
  # project logo from the database is used in both modes.
  defp logo_dark_url(%ThemeSettings{logo_content_type: type}, _instance) when is_binary(type),
    do: nil

  defp logo_dark_url(_settings, instance) do
    if instance[:logo_file] && instance[:logo_dark_file], do: "/theme/logo-dark"
  end

  @doc """
  Instance values from `config :keila, Keila.Themes`. Invalid colours and
  unknown fonts are ignored.
  """
  @spec instance_config() :: Keyword.t()
  def instance_config do
    config = Application.get_env(:keila, __MODULE__, [])

    Enum.filter(config, fn
      {key, value} when key in [:accent_color, :accent_dark_color, :accent_text_color] ->
        Color.valid?(value)

      {key, value} when key in [:heading_font, :body_font] ->
        value in font_keys()

      {_key, value} ->
        is_binary(value) and value != ""
    end)
  end

  # ---------------------------------------------------------------------------
  # CSS
  # ---------------------------------------------------------------------------

  @doc """
  CSS custom properties for the root element: the accent palette
  `--accent-50` to `--accent-950` (as `r g b` channels), `--accent-text`,
  `--font-heading` and `--font-body`.

  The result only contains values produced here from validated settings.
  """
  @spec css_variables(Theme.t()) :: String.t()
  def css_variables(%Theme{} = theme) do
    shades = palette(theme)

    palette =
      shades
      |> Enum.sort_by(fn {shade, _} -> String.to_integer(shade) end)
      |> Enum.map(fn {shade, hex} -> "--accent-#{shade}: #{channels(hex)}" end)

    (palette ++
       [
         "--accent-text: #{channels(theme.accent_text_color)}",
         "--accent-on-400: #{button_text(shades["400"], theme)}",
         "--accent-on-500: #{channels(theme.accent_on_color)}",
         "--accent-on-600: #{button_text(shades["600"], theme)}",
         "--accent-ink: #{channels(ink(theme.accent_color))}",
         "--accent-ink-light: #{channels(light_ink(theme.accent_color))}",
         "--font-heading: #{font_stack(theme.heading_font)}",
         "--font-body: #{font_stack(theme.body_font)}"
       ])
    |> Enum.join("; ")
  end

  @doc """
  True if the theme shows the default EventLetter brand: the default name and
  no logo. Pages then show the name without a logo.
  """
  @spec default_brand?(Theme.t()) :: boolean()
  def default_brand?(%Theme{name: name, logo_url: logo_url}),
    do: name in [@default_name, @former_default_name] and is_nil(logo_url)

  @doc """
  `@font-face` rules for the instance font files, or `nil`.
  """
  @spec font_face_css(Theme.t()) :: String.t() | nil
  def font_face_css(%Theme{} = theme) do
    [
      theme.heading_font_url && font_face("EventletterHeading", theme.heading_font_url),
      theme.body_font_url && font_face("EventletterBody", theme.body_font_url)
    ]
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> nil
      rules -> Enum.join(rules, "\n")
    end
  end

  defp font_face(family, url) do
    ~s|@font-face { font-family: "#{family}"; src: url("#{url}") format("woff2"); font-display: swap; }|
  end

  @doc "The palette `shade => #rrggbb` of a theme."
  @spec palette(Theme.t()) :: %{String.t() => String.t()}
  def palette(%Theme{accent_color: accent, accent_dark_color: dark}) do
    if accent == @defaults.accent_color and dark == @defaults.accent_dark_color do
      @default_palette
    else
      generate_palette(accent, dark)
    end
  end

  defp generate_palette(accent_hex, dark_hex) do
    {:ok, accent} = Color.parse(accent_hex)
    {:ok, dark} = Color.parse(dark_hex)
    white = {255, 255, 255}
    black = {0, 0, 0}

    %{
      "50" => Color.mix(accent, white, 0.92),
      "100" => Color.mix(accent, white, 0.82),
      "200" => Color.mix(accent, white, 0.64),
      "300" => Color.mix(accent, white, 0.44),
      "400" => Color.mix(accent, white, 0.22),
      "500" => accent,
      "600" => Color.mix(accent, dark, 0.5),
      "700" => dark,
      "800" => Color.mix(dark, black, 0.25),
      "900" => Color.mix(dark, black, 0.45),
      "950" => Color.mix(dark, black, 0.65)
    }
    |> Map.new(fn {shade, rgb} -> {shade, Color.to_hex(rgb)} end)
  end

  defp button_text(background, theme) do
    on_color(background, %{accent_text_color: theme.accent_on_color}, []) |> channels()
  end

  defp channels(hex) do
    {:ok, rgb} = Color.parse(hex)
    Color.to_channels(rgb)
  end

  @doc "The CSS font stack of a font key."
  @spec font_stack(String.t()) :: String.t()
  def font_stack(key) do
    case List.keyfind(@fonts, key, 0) do
      {_key, _label, stack} -> stack
      nil -> font_stack(@defaults.body_font)
    end
  end

  # ---------------------------------------------------------------------------
  # Project settings
  # ---------------------------------------------------------------------------

  @doc "Returns the theme settings of a project, or `nil`."
  @spec get_project_settings(Keila.Projects.Project.id()) :: ThemeSettings.t() | nil
  def get_project_settings(project_id) do
    Repo.get_by(ThemeSettings, project_id: project_id)
  end

  @doc "Returns the theme settings of a project, or new empty settings."
  @spec get_or_new_project_settings(Keila.Projects.Project.id()) :: ThemeSettings.t()
  def get_or_new_project_settings(project_id) do
    get_project_settings(project_id) || %ThemeSettings{project_id: project_id}
  end

  @doc """
  Validates and saves the theme settings of a project. The resolved colours
  (with instance values and defaults for empty fields) must have a contrast
  of at least #{@min_contrast}:1 between dark accent and white, and an own
  text colour one of #{@min_text_contrast}:1 on the accent colour.
  """
  @spec update_project_settings(Keila.Projects.Project.id(), map()) ::
          {:ok, ThemeSettings.t()} | {:error, Ecto.Changeset.t()}
  def update_project_settings(project_id, params) do
    project_id
    |> get_or_new_project_settings()
    |> ThemeSettings.changeset(params)
    |> validate_contrast(project_id)
    |> Repo.insert_or_update()
  end

  @doc "Returns a changeset with the contrast checks applied, for previews."
  @spec change_project_settings(ThemeSettings.t(), map()) :: Ecto.Changeset.t()
  def change_project_settings(%ThemeSettings{} = settings, params \\ %{}) do
    settings
    |> ThemeSettings.changeset(params)
    |> validate_contrast(settings.project_id)
  end

  defp validate_contrast(%Ecto.Changeset{valid?: false} = changeset, _project_id), do: changeset

  defp validate_contrast(changeset, project_id) do
    theme = resolve(Ecto.Changeset.apply_changes(changeset), project_id)
    {:ok, dark} = Color.parse(theme.accent_dark_color)

    changeset
    |> check_text_contrast(theme)
    |> check_contrast(
      :accent_dark_color,
      dark,
      {255, 255, 255},
      "has too little contrast to white"
    )
  end

  # Only a text colour of the project itself: the colour chosen without one is
  # always readable.
  defp check_text_contrast(changeset, theme) do
    if Ecto.Changeset.get_field(changeset, :accent_text_color) do
      {:ok, text} = Color.parse(theme.accent_text_color)
      {:ok, accent} = Color.parse(theme.accent_color)
      message = "has too little contrast to the accent colour"

      check_contrast(changeset, :accent_text_color, text, accent, message, @min_text_contrast)
    else
      changeset
    end
  end

  defp check_contrast(changeset, field, a, b, message, minimum \\ @min_contrast) do
    if Color.contrast(a, b) >= minimum do
      changeset
    else
      ratio = :erlang.float_to_binary(Color.contrast(a, b), decimals: 1)
      Ecto.Changeset.add_error(changeset, field, "#{message} (#{ratio}:1)")
    end
  end

  @doc """
  Stores a logo for a project. Accepts PNG and SVG files up to
  #{ThemeSettings.max_logo_size()} bytes; the type is checked by content.
  """
  @spec put_project_logo(Keila.Projects.Project.id(), binary()) ::
          {:ok, ThemeSettings.t()} | {:error, :too_large | :invalid_type | Ecto.Changeset.t()}
  def put_project_logo(project_id, data) when is_binary(data) do
    with :ok <- check_logo_size(data),
         {:ok, content_type} <- logo_type(data) do
      project_id
      |> get_or_new_project_settings()
      |> ThemeSettings.logo_changeset(data, content_type)
      |> Repo.insert_or_update()
    end
  end

  @doc "Removes the logo of a project."
  @spec delete_project_logo(Keila.Projects.Project.id()) :: :ok
  def delete_project_logo(project_id) do
    case get_project_settings(project_id) do
      nil -> :ok
      settings -> settings |> ThemeSettings.remove_logo_changeset() |> Repo.update!() && :ok
    end
  end

  @doc "Returns `{data, content_type}` of a project's logo, or `nil`."
  @spec get_project_logo(term()) :: {binary(), String.t()} | nil
  def get_project_logo(project_id) do
    from(s in ThemeSettings,
      where:
        s.project_id == ^project_id and not is_nil(s.logo_data) and
          not is_nil(s.logo_content_type),
      select: {s.logo_data, s.logo_content_type}
    )
    |> Repo.one()
  rescue
    Ecto.Query.CastError -> nil
  end

  @doc "Reads and checks the instance logo file. Returns `{data, content_type}` or `nil`."
  @spec get_instance_logo() :: {binary(), String.t()} | nil
  def get_instance_logo do
    with path when is_binary(path) <- instance_config()[:logo_file],
         {:ok, data} <- File.read(path),
         :ok <- check_logo_size(data),
         {:ok, content_type} <- logo_type(data) do
      {data, content_type}
    else
      _ -> nil
    end
  end

  @doc "Reads and checks the instance logo for dark mode. Returns `{data, content_type}` or `nil`."
  @spec get_instance_logo_dark() :: {binary(), String.t()} | nil
  def get_instance_logo_dark do
    with path when is_binary(path) <- instance_config()[:logo_dark_file],
         {:ok, data} <- File.read(path),
         :ok <- check_logo_size(data),
         {:ok, content_type} <- logo_type(data) do
      {data, content_type}
    else
      _ -> nil
    end
  end

  @doc "Reads an instance font file (`:heading` or `:body`). Returns the data or `nil`."
  @spec get_instance_font(:heading | :body) :: binary() | nil
  def get_instance_font(kind) when kind in [:heading, :body] do
    key = if kind == :heading, do: :heading_font_file, else: :body_font_file

    with path when is_binary(path) <- instance_config()[key],
         {:ok, "wOF2" <> _ = data} <- File.read(path) do
      data
    else
      _ -> nil
    end
  end

  defp check_logo_size(data) do
    if byte_size(data) <= ThemeSettings.max_logo_size(), do: :ok, else: {:error, :too_large}
  end

  defp logo_type(<<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _::binary>>), do: {:ok, "image/png"}

  defp logo_type(data) do
    head = data |> binary_part(0, min(byte_size(data), 1024)) |> String.downcase()

    if String.valid?(data) and String.contains?(head, "<svg"),
      do: {:ok, "image/svg+xml"},
      else: {:error, :invalid_type}
  end
end
