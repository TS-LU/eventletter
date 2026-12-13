defmodule KeilaWeb.ExportComponents do
  @moduledoc """
  Download of a list with people (ADR 0025): a small form that asks what the
  list is for, or a short note when the project does not export lists.
  """
  use Phoenix.Component
  use KeilaWeb.Gettext

  import KeilaWeb.IconHelper

  alias KeilaWeb.Router.Helpers, as: Routes

  attr :conn, Plug.Conn, required: true
  attr :project_id, :any, required: true
  attr :action, :string, required: true
  attr :label, :string, default: nil, doc: "text of the button of a download that is no table"
  attr :tables, :boolean, default: true, doc: "false for a download that has one form only"
  attr :rest, :global

  @spec list_download(map()) :: Phoenix.LiveView.Rendered.t()
  def list_download(assigns) do
    assigns = assign(assigns, :allowed, Keila.Exports.lists?(assigns.project_id))

    ~H"""
    <form
      :if={@allowed}
      method="get"
      action={@action}
      class="flex flex-wrap items-center gap-2"
      {@rest}
    >
      <label class="sr-only" for="export-purpose">
        {dgettext("eventletter", "What is the list for?")}
      </label>
      <select id="export-purpose" name="purpose" required class="text-black min-h-[2.75rem]">
        <option value="">{dgettext("eventletter", "What is the list for?")}</option>
        <option :for={purpose <- Keila.Exports.purposes()} value={purpose}>
          {purpose_label(purpose)}
        </option>
      </select>
      <button
        :for={{format, label} <- [{"xlsx", "XLSX"}, {"csv", "CSV"}]}
        :if={@tables}
        type="submit"
        name="format"
        value={format}
        class="button button--text min-h-[2.75rem]"
      >
        {render_icon(:download)} {label}
      </button>
      <button :if={!@tables} type="submit" class="button button--text min-h-[2.75rem]">
        {render_icon(:download)} {@label}
      </button>
    </form>
    <p :if={!@allowed} class="text-sm text-gray-400" data-test="lists-off">
      {dgettext("eventletter", "Lists of people are not exported in this project.")}
      <a class="underline" href={Routes.project_settings_path(@conn, :show, @project_id, "data")}>
        {dgettext("eventletter", "Settings")}
      </a>
    </p>
    """
  end

  attr :project_id, :any, required: true
  attr :path, :string, required: true, doc: "path of the download without the format"

  @doc "Links to the numbers of one item as CSV and XLSX."
  @spec numbers_download(map()) :: Phoenix.LiveView.Rendered.t()
  def numbers_download(assigns) do
    ~H"""
    <div
      :if={Keila.Exports.level(@project_id) != :off}
      class="flex flex-wrap items-center gap-2"
      data-test="numbers-download"
    >
      <span class="text-sm text-gray-400">{dgettext("eventletter", "Numbers as a table")}</span>
      <a
        :for={{format, label} <- [{"xlsx", "XLSX"}, {"csv", "CSV"}]}
        href={with_format(@path, format)}
        class="button button--text min-h-[2.75rem]"
        download
      >
        {render_icon(:download)} {label}
      </a>
    </div>
    """
  end

  attr :project_id, :any, required: true
  attr :path, :string, required: true

  @doc "Link to the archive PDF of one item."
  @spec archive_download(map()) :: Phoenix.LiveView.Rendered.t()
  def archive_download(assigns) do
    ~H"""
    <div
      :if={Keila.Exports.level(@project_id) != :off}
      class="flex flex-wrap items-center gap-2"
      data-test="archive-download"
    >
      <span class="text-sm text-gray-400">{dgettext("eventletter", "Record to keep")}</span>
      <a href={@path} class="button button--text min-h-[2.75rem]" download>
        {render_icon(:download)} PDF
      </a>
    </div>
    """
  end

  defp with_format(path, format) do
    separator = if String.contains?(path, "?"), do: "&", else: "?"
    path <> separator <> "format=" <> format
  end

  @doc "Name of a purpose."
  @spec purpose_label(String.t()) :: String.t()
  def purpose_label("proof"), do: dgettext("eventletter", "Proof")
  def purpose_label("accounting"), do: dgettext("eventletter", "Accounting")
  def purpose_label("attendance"), do: dgettext("eventletter", "Attendance")
  def purpose_label(other), do: other
end
