defmodule Keila.Mailings.CampaignAttachments do
  @moduledoc """
  PDF files sent with a campaign (ADR 0005).

  Files are stored privately in the database (`Keila.Events.Attachment`,
  table `events_attachments` with `campaign_id`), never under a public URL.
  At most #{Keila.Events.Attachment.max_files()} files and 10 MB together per
  campaign. Files can only be changed until sending has started. When the campaign is sent, every message gets one
  `message_attachments` row per file.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Events.Attachment
  alias Keila.Mailings.{Campaign, Message, MessageAttachment}

  @type error :: :campaign_sent | :not_a_pdf | :too_large | :too_many_files | Ecto.Changeset.t()

  @doc "Returns the files of a campaign without their content, oldest first."
  @spec list(Campaign.t() | Campaign.id()) :: [Attachment.t()]
  def list(%Campaign{id: id}), do: list(id)

  def list(campaign_id) do
    from(a in Attachment,
      where: a.campaign_id == ^campaign_id,
      order_by: [asc: a.inserted_at, asc: a.id]
    )
    |> Repo.all()
  end

  @doc """
  Returns `true` if the files of a campaign can be downloaded from its
  public archive page (campaign setting, off by default).
  """
  @spec archive_downloads?(Campaign.t()) :: boolean()
  def archive_downloads?(%Campaign{settings: %{archive_attachments: true}}), do: true
  def archive_downloads?(%Campaign{}), do: false

  @doc """
  Token of the archive download link of a file: an HMAC of the file id with
  a key derived from `SECRET_KEY_BASE`, so links cannot be guessed.
  """
  @spec archive_token(term()) :: String.t()
  def archive_token(attachment_id) do
    key = Application.get_env(:keila, KeilaWeb.Endpoint) |> Keyword.fetch!(:secret_key_base)

    :crypto.mac(:hmac, :sha256, key, "campaign-archive-file:" <> to_string(attachment_id))
    |> Base.url_encode64(padding: false)
  end

  @doc """
  Returns a file for the public archive if downloads are switched on for the
  campaign and the token matches, otherwise `nil`. The caller must make sure
  that the campaign is public.
  """
  @spec get_for_archive(Campaign.t(), term(), term()) :: Attachment.t() | nil
  def get_for_archive(%Campaign{} = campaign, attachment_id, token)
      when is_binary(attachment_id) and is_binary(token) do
    with true <- archive_downloads?(campaign),
         true <- Plug.Crypto.secure_compare(archive_token(attachment_id), token) do
      get(campaign, attachment_id)
    else
      _ -> nil
    end
  end

  def get_for_archive(_campaign, _attachment_id, _token), do: nil

  @doc "Returns one file of a campaign including its content, or `nil`."
  @spec get(Campaign.t(), term()) :: Attachment.t() | nil
  def get(%Campaign{id: campaign_id}, id) do
    from(a in Attachment,
      where: a.campaign_id == ^campaign_id and a.id == ^id,
      select: a,
      select_merge: %{data: a.data}
    )
    |> Repo.one()
  rescue
    Ecto.Query.CastError -> nil
  end

  @doc """
  Adds a PDF file to a draft campaign. `upload` needs `:path` and `:filename`.
  """
  @spec add(Campaign.t(), %{path: Path.t(), filename: String.t()}) ::
          {:ok, Attachment.t()} | {:error, error()}
  def add(%Campaign{} = campaign, %{path: path, filename: filename}) do
    with :ok <- check_draft(campaign),
         {:ok, data} <- File.read(path),
         :ok <- check_pdf(data) do
      Repo.transaction(fn ->
        campaign = lock_campaign!(campaign)
        if not draft?(campaign), do: Repo.rollback(:campaign_sent)
        existing = list(campaign)

        case check_limits(existing, byte_size(data)) do
          :ok -> insert!(campaign, Attachment.clean_filename(filename), data)
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  defp insert!(campaign, filename, data) do
    %{
      project_id: campaign.project_id,
      campaign_id: campaign.id,
      filename: filename,
      content_type: "application/pdf",
      byte_size: byte_size(data),
      data: data
    }
    |> Attachment.campaign_changeset()
    |> Repo.insert()
    |> case do
      {:ok, attachment} -> %{attachment | data: nil}
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  @doc "Removes a file from a draft campaign."
  @spec delete(Campaign.t(), term()) :: :ok | {:error, :campaign_sent | :not_found}
  def delete(%Campaign{} = campaign, attachment_id) do
    Repo.transaction(fn ->
      campaign = lock_campaign!(campaign)
      if not draft?(campaign), do: Repo.rollback(:campaign_sent)

      from(a in Attachment, where: a.campaign_id == ^campaign.id and a.id == ^attachment_id)
      |> Repo.delete_all()
    end)
    |> case do
      {:ok, {1, _}} -> :ok
      {:ok, _} -> {:error, :not_found}
      {:error, _} = error -> error
    end
  rescue
    _ in [Ecto.Query.CastError, Ecto.NoResultsError] -> {:error, :not_found}
  end

  @doc "Copies the files of one campaign to another (used when a campaign is copied)."
  @spec copy(Campaign.t(), Campaign.t()) :: :ok
  def copy(%Campaign{} = from_campaign, %Campaign{} = to_campaign) do
    from(a in Attachment,
      where: a.campaign_id == ^from_campaign.id,
      order_by: [asc: a.inserted_at, asc: a.id],
      select: {a.filename, a.data}
    )
    |> Repo.all()
    |> Enum.each(fn {filename, data} ->
      insert!(to_campaign, filename, data)
    end)
  end

  @doc """
  Checks the limits again when sending starts. Returns `:ok` or an error.
  """
  @spec check_before_sending(Campaign.t()) :: :ok | {:error, :too_large | :too_many_files}
  def check_before_sending(%Campaign{} = campaign) do
    existing = list(campaign)

    if length(existing) > Attachment.max_files(),
      do: {:error, :too_many_files},
      else: check_limits(existing, 0)
  end

  @doc """
  Creates one `message_attachments` row per message of the campaign and
  file. Called inside the transaction that creates the campaign's messages.
  """
  @spec attach_to_messages(Campaign.t()) :: non_neg_integer()
  def attach_to_messages(%Campaign{} = campaign) do
    files = list(campaign)

    files
    |> Enum.with_index()
    |> Enum.map(fn {file, position} ->
      {:ok, file_id} = Attachment.Id.dump(file.id)

      {count, _} =
        Repo.insert_all(
          MessageAttachment,
          from(m in Message,
            where: m.campaign_id == ^campaign.id,
            select: %{
              message_id: m.id,
              file_id: ^file_id,
              filename: ^file.filename,
              content_type: ^file.content_type,
              position: ^position,
              inserted_at: fragment("now()")
            }
          )
        )

      count
    end)
    |> Enum.sum()
  end

  @doc "Returns the files of a campaign as `Swoosh.Attachment` structs (for test emails)."
  @spec swoosh_attachments(Campaign.t() | Campaign.id()) :: [Swoosh.Attachment.t()]
  def swoosh_attachments(%Campaign{id: id}), do: swoosh_attachments(id)
  def swoosh_attachments(nil), do: []

  def swoosh_attachments(campaign_id) do
    from(a in Attachment,
      where: a.campaign_id == ^campaign_id,
      order_by: [asc: a.inserted_at, asc: a.id],
      select: {a.filename, a.content_type, a.data}
    )
    |> Repo.all()
    |> Enum.map(fn {filename, content_type, data} ->
      Swoosh.Attachment.new({:data, data}, filename: filename, content_type: content_type)
    end)
  end

  @doc "`true` while files can be changed, i.e. until sending has started."
  @spec draft?(Campaign.t()) :: boolean()
  def draft?(%Campaign{sent_at: nil}), do: true
  def draft?(%Campaign{}), do: false

  defp check_draft(campaign), do: if(draft?(campaign), do: :ok, else: {:error, :campaign_sent})

  defp check_pdf(data), do: if(Attachment.pdf?(data), do: :ok, else: {:error, :not_a_pdf})

  defp check_limits(existing, new_size) do
    cond do
      new_size > 0 and length(existing) >= Attachment.max_files() ->
        {:error, :too_many_files}

      Enum.sum_by(existing, & &1.byte_size) + new_size > Attachment.max_byte_size() ->
        {:error, :too_large}

      true ->
        :ok
    end
  end

  defp lock_campaign!(campaign) do
    from(c in Campaign, where: c.id == ^campaign.id, lock: "FOR UPDATE")
    |> Repo.one!()
  end
end
