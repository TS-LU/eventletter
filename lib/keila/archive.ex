defmodule Keila.Archive do
  @moduledoc """
  PDF files of emails, events, date polls and dossiers, to be kept as a
  record (ADR 0026). `Keila.Archive.Documents` collects what a file says, this
  module lays it out with Typst. Nothing is stored.

  A document is a map:

    * `:title`, `:kind`, `:footer`, `:lang`: strings
    * `:meta`: list of `[label, value]` for the cover
    * `:sections`: list of `%{heading: String.t(), blocks: [block]}`
    * `:files`: originals to embed, `%{name:, mime:, data:}`
    * `:attachments`: PDF files to embed and append,
      `%{name:, caption:, size:, load:}`, where `load` returns the content

  The attached files of one document together have a limit of size and of
  pages, so that one download cannot exhaust the server.
  """

  @template_file "priv/typst/archive.typ"
  @external_resource @template_file
  # Typst evaluates its input as an Elixir template. The source is fixed at
  # compile time and data only ever goes in as a file of its own.
  @template File.read!(@template_file)

  # Files without fonts of the machine look the same everywhere.
  @options [system_fonts: false]

  @max_attachment_bytes 50_000_000
  @max_attachment_pages 300

  @type document :: map()
  @type error :: :attachments_too_large | :too_many_pages | String.t()

  @doc "Most bytes of attached files in one document."
  def max_attachment_bytes, do: @max_attachment_bytes

  @doc "Most pages of attached files in one document."
  def max_attachment_pages, do: @max_attachment_pages

  @doc "Lays the document out as a PDF."
  @spec pdf(document()) :: {:ok, binary()} | {:error, error()}
  def pdf(document) do
    # The sizes are known beforehand: too much is not even read.
    with :ok <- check_size(document.attachments),
         {files, file_assets} = prepare(document.files, "file"),
         {attachments, attachment_assets} = prepare_attachments(document.attachments),
         :ok <- check_pages(attachments) do
      render(document, files, file_assets, attachments, attachment_assets)
    end
  end

  defp check_size(attachments) do
    if Enum.sum(Enum.map(attachments, & &1.size)) > @max_attachment_bytes,
      do: {:error, :attachments_too_large},
      else: :ok
  end

  defp check_pages(attachments) do
    if Enum.sum(Enum.map(attachments, & &1.pages)) > @max_attachment_pages,
      do: {:error, :too_many_pages},
      else: :ok
  end

  defp render(document, files, file_assets, attachments, attachment_assets) do
    data =
      document
      |> Map.take([:title, :kind, :footer, :lang, :meta, :sections])
      |> Map.merge(%{files: files, attachments: attachments})
      |> Map.update!(:lang, &language/1)
      |> add_note_for_unreadable(document)

    assets = [{"data.json", Jason.encode!(data)}] ++ file_assets ++ attachment_assets

    compile(@template, assets)
  end

  # Typst takes the language only, without a region.
  defp language(locale), do: locale |> String.split(["_", "-"]) |> hd()

  # A file that makes the library fail must not take the request down.
  defp compile(source, assets) do
    Typst.render_to_pdf(source, [], [assets: assets] ++ @options)
  rescue
    error -> {:error, Exception.message(error)}
  end

  @doc "Number of pages of a PDF file, or `:error` when Typst cannot show it."
  @spec page_count(binary()) :: {:ok, pos_integer()} | :error
  def page_count(data) do
    # Asking for a page that no file has names the number of pages it has.
    case compile(~S|#image("a.pdf", page: 1000000)|, [{"a.pdf", data}]) do
      {:error, message} ->
        case Regex.run(~r/only has (\d+) page/, message) do
          [_, count] -> {:ok, String.to_integer(count)}
          nil -> :error
        end

      {:ok, _} ->
        :error
    end
  end

  # Gives every embedded file a name of its own and a place in Typst.
  defp prepare(files, prefix) do
    files
    |> Enum.with_index(1)
    |> Enum.map(fn {file, i} ->
      asset = "#{prefix}-#{i}"
      {%{name: unique_name(i, file.name), mime: file.mime, asset: asset}, {asset, file.data}}
    end)
    |> Enum.unzip()
  end

  defp prepare_attachments(attachments) do
    attachments
    |> Enum.with_index(1)
    |> Enum.map(fn {file, i} ->
      asset = "attachment-#{i}.pdf"
      data = file.load.()

      pages =
        case page_count(data) do
          {:ok, count} -> count
          :error -> 0
        end

      entry = %{
        name: unique_name(i, file.name),
        caption: file.caption,
        pages: pages,
        asset: asset
      }

      {entry, {asset, data}}
    end)
    |> Enum.unzip()
  end

  defp unique_name(i, name),
    do: String.pad_leading(to_string(i), 2, "0") <> "-" <> name

  defp add_note_for_unreadable(data, document) do
    unreadable =
      data.attachments
      |> Enum.zip(document.attachments)
      |> Enum.filter(fn {entry, _} -> entry.pages == 0 end)
      |> Enum.map(fn {_, file} -> file.caption end)

    if unreadable == [] do
      data
    else
      section = Keila.Archive.Documents.unreadable_section(unreadable)
      Map.update!(data, :sections, &(&1 ++ [section]))
    end
  end
end
