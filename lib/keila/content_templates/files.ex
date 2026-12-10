defmodule Keila.ContentTemplates.Files do
  @moduledoc """
  PDF files of content templates (ADR 0010).

  They are stored like campaign files (`Keila.Events.Attachment`, table
  `events_attachments` with `content_template_id`) and share their limits:
  at most #{Keila.Events.Attachment.max_files()} files and 10 MB together.
  Files are copied, never shared: a campaign made from a template gets its
  own copies, and so does a template saved from a campaign.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.ContentTemplates.ContentTemplate
  alias Keila.Events.Attachment
  alias Keila.Mailings.Campaign

  @type error :: :not_a_pdf | :too_large | :too_many_files | Ecto.Changeset.t()

  @doc "Returns the files of a template without their content, oldest first."
  @spec list(ContentTemplate.t()) :: [Attachment.t()]
  def list(%ContentTemplate{id: id}) do
    from(a in Attachment,
      where: a.content_template_id == ^id,
      order_by: [asc: a.inserted_at, asc: a.id]
    )
    |> Repo.all()
  end

  @doc "Returns one file of a template including its content, or `nil`."
  @spec get(ContentTemplate.t(), term()) :: Attachment.t() | nil
  def get(%ContentTemplate{id: template_id}, id) do
    from(a in Attachment,
      where: a.content_template_id == ^template_id and a.id == ^id,
      select: a,
      select_merge: %{data: a.data}
    )
    |> Repo.one()
  rescue
    Ecto.Query.CastError -> nil
  end

  @doc "Adds a PDF file to a template. `upload` needs `:path` and `:filename`."
  @spec add(ContentTemplate.t(), %{path: Path.t(), filename: String.t()}) ::
          {:ok, Attachment.t()} | {:error, error()}
  def add(%ContentTemplate{} = template, %{path: path, filename: filename}) do
    with {:ok, data} <- File.read(path),
         :ok <- check_pdf(data) do
      Repo.transaction(fn ->
        template = lock!(template)

        case check_limits(list(template), byte_size(data)) do
          :ok -> insert!(template, Attachment.clean_filename(filename), data)
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @doc "Removes a file from a template."
  @spec delete(ContentTemplate.t(), term()) :: :ok | {:error, :not_found}
  def delete(%ContentTemplate{id: template_id}, attachment_id) do
    from(a in Attachment,
      where: a.content_template_id == ^template_id and a.id == ^attachment_id
    )
    |> Repo.delete_all()
    |> case do
      {1, _} -> :ok
      _ -> {:error, :not_found}
    end
  rescue
    Ecto.Query.CastError -> {:error, :not_found}
  end

  @doc "Copies the files of a template to another template."
  @spec copy(ContentTemplate.t(), ContentTemplate.t()) :: :ok
  def copy(%ContentTemplate{} = from_template, %ContentTemplate{} = to_template) do
    from_template.id
    |> file_contents(:content_template_id)
    |> Enum.each(fn {filename, data} ->
      {:ok, _} = Repo.transaction(fn -> insert!(to_template, filename, data) end)
    end)
  end

  @doc "Copies the files of a template to a new campaign."
  @spec copy_to_campaign(ContentTemplate.t(), Campaign.t()) :: :ok
  def copy_to_campaign(%ContentTemplate{} = template, %Campaign{} = campaign) do
    template.id
    |> file_contents(:content_template_id)
    |> Enum.each(fn {filename, data} ->
      %{
        project_id: campaign.project_id,
        campaign_id: campaign.id,
        filename: filename,
        content_type: "application/pdf",
        byte_size: byte_size(data),
        data: data
      }
      |> Attachment.campaign_changeset()
      |> Repo.insert!()
    end)
  end

  @doc "Copies the files of a campaign to a new template."
  @spec copy_from_campaign(Campaign.t(), ContentTemplate.t()) :: :ok
  def copy_from_campaign(%Campaign{id: nil}, _template), do: :ok

  def copy_from_campaign(%Campaign{} = campaign, %ContentTemplate{} = template) do
    campaign.id
    |> file_contents(:campaign_id)
    |> Enum.each(fn {filename, data} ->
      {:ok, _} = Repo.transaction(fn -> insert!(template, filename, data) end)
    end)
  end

  @doc "Copies the files of a template to a new event."
  @spec copy_to_event(ContentTemplate.t(), Keila.Events.Event.t()) :: :ok
  def copy_to_event(%ContentTemplate{} = template, %Keila.Events.Event{} = event) do
    template.id
    |> file_contents(:content_template_id)
    |> Enum.each(fn {filename, data} ->
      %{
        project_id: event.project_id,
        event_id: event.id,
        filename: filename,
        content_type: "application/pdf",
        byte_size: byte_size(data),
        data: data
      }
      |> Attachment.creation_changeset()
      |> Repo.insert!()
    end)
  end

  @doc "Copies the files of an event to a new template."
  @spec copy_from_event(Keila.Events.Event.t(), ContentTemplate.t()) :: :ok
  def copy_from_event(%Keila.Events.Event{} = event, %ContentTemplate{} = template) do
    event.id
    |> file_contents(:event_id)
    |> Enum.each(fn {filename, data} ->
      {:ok, _} = Repo.transaction(fn -> insert!(template, filename, data) end)
    end)
  end

  defp file_contents(owner_id, column) do
    from(a in Attachment,
      where: field(a, ^column) == ^owner_id,
      order_by: [asc: a.inserted_at, asc: a.id],
      select: {a.filename, a.data}
    )
    |> Repo.all()
  end

  defp insert!(template, filename, data) do
    %{
      project_id: template.project_id,
      content_template_id: template.id,
      filename: filename,
      content_type: "application/pdf",
      byte_size: byte_size(data),
      data: data
    }
    |> Attachment.template_changeset()
    |> Repo.insert()
    |> case do
      {:ok, attachment} -> %{attachment | data: nil}
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  defp lock!(template) do
    from(t in ContentTemplate, where: t.id == ^template.id, lock: "FOR UPDATE")
    |> Repo.one!()
  end

  defp check_pdf(data), do: if(Attachment.pdf?(data), do: :ok, else: {:error, :not_a_pdf})

  defp check_limits(existing, new_size) do
    cond do
      length(existing) >= Attachment.max_files() ->
        {:error, :too_many_files}

      Enum.sum_by(existing, & &1.byte_size) + new_size > Attachment.max_byte_size() ->
        {:error, :too_large}

      true ->
        :ok
    end
  end
end
