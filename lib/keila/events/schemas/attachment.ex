defmodule Keila.Events.Attachment do
  @moduledoc """
  A file (PDF) that is sent with the emails of an event, for example the
  agenda of a meeting, with a campaign (ADR 0005), or with a message to a
  group of participants (ADR 0009), or kept with a content template
  (ADR 0010). Exactly one of `event_id`, `campaign_id`, `event_message_id`
  and `content_template_id` is set.

  The content is stored in the database so that it is part of every backup
  and never reachable under a public URL. `data` is only loaded when an
  email is built or a participant downloads the file.
  """
  use Keila.Schema, prefix: "evf"

  @max_byte_size 10_000_000
  @max_files 5

  @doc "Maximum size of all attachments of one event or campaign together, in bytes."
  def max_byte_size, do: @max_byte_size

  @doc "Maximum number of attachments of one event or campaign."
  def max_files, do: @max_files

  schema "events_attachments" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:event, Keila.Events.Event, type: Keila.Events.Event.Id)
    belongs_to(:campaign, Keila.Mailings.Campaign, type: Keila.Mailings.Campaign.Id)
    belongs_to(:event_message, Keila.Events.EventMessage, type: Keila.Events.EventMessage.Id)

    belongs_to(:content_template, Keila.ContentTemplates.ContentTemplate,
      type: Keila.ContentTemplates.ContentTemplate.Id
    )

    field(:filename, :string)
    field(:content_type, :string)
    field(:byte_size, :integer)
    field(:data, :binary, load_in_query: false)

    timestamps()
  end

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:project_id, :event_id, :filename, :content_type, :byte_size, :data])
    |> validate_required([:project_id, :event_id, :filename, :content_type, :byte_size, :data])
    |> validate_file()
    |> validate_assoc_project(:event, Keila.Events.Event)
  end

  @doc "Changeset for a file of a campaign (ADR 0005)."
  @spec campaign_changeset(map()) :: Ecto.Changeset.t(t())
  def campaign_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:project_id, :campaign_id, :filename, :content_type, :byte_size, :data])
    |> validate_required([
      :project_id,
      :campaign_id,
      :filename,
      :content_type,
      :byte_size,
      :data
    ])
    |> validate_file()
    |> validate_assoc_project(:campaign, Keila.Mailings.Campaign)
    |> check_constraint(:campaign_id, name: :events_attachments_one_owner)
  end

  @doc "Changeset for the file of a message to participants (ADR 0009)."
  @spec message_changeset(map()) :: Ecto.Changeset.t(t())
  def message_changeset(params) do
    %__MODULE__{}
    |> cast(params, [
      :project_id,
      :event_message_id,
      :filename,
      :content_type,
      :byte_size,
      :data
    ])
    |> validate_required([
      :project_id,
      :event_message_id,
      :filename,
      :content_type,
      :byte_size,
      :data
    ])
    |> validate_file()
    |> validate_assoc_project(:event_message, Keila.Events.EventMessage)
    |> check_constraint(:event_message_id, name: :events_attachments_one_owner)
  end

  @doc "Changeset for a file of a content template (ADR 0010)."
  @spec template_changeset(map()) :: Ecto.Changeset.t(t())
  def template_changeset(params) do
    %__MODULE__{}
    |> cast(params, [
      :project_id,
      :content_template_id,
      :filename,
      :content_type,
      :byte_size,
      :data
    ])
    |> validate_required([
      :project_id,
      :content_template_id,
      :filename,
      :content_type,
      :byte_size,
      :data
    ])
    |> validate_file()
    |> validate_assoc_project(:content_template, Keila.ContentTemplates.ContentTemplate)
    |> check_constraint(:content_template_id, name: :events_attachments_one_owner)
  end

  @doc "Returns `true` if the data starts like a PDF file."
  @spec pdf?(binary()) :: boolean()
  def pdf?("%PDF-" <> _), do: true
  def pdf?(_data), do: false

  @doc "Cleans an uploaded file name and makes sure it ends with `.pdf`."
  @spec clean_filename(term()) :: String.t()
  def clean_filename(filename) do
    name =
      filename
      |> to_string()
      |> Path.basename()
      |> String.replace(~r/[\x00-\x1f\x7f"\\\/]/u, "")
      |> String.trim()
      |> String.slice(0, 200)

    cond do
      name in ["", ".pdf"] -> "attachment.pdf"
      String.ends_with?(String.downcase(name), ".pdf") -> name
      true -> name <> ".pdf"
    end
  end

  defp validate_file(changeset) do
    changeset
    |> validate_length(:filename, max: 255)
    |> validate_inclusion(:content_type, ["application/pdf"])
    |> validate_number(:byte_size, greater_than: 0, less_than_or_equal_to: @max_byte_size)
  end
end
