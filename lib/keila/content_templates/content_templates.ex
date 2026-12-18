defmodule Keila.ContentTemplates do
  @moduledoc """
  Content templates (ADR 0010): reusable texts that sit outside the campaign
  list.

  A campaign template keeps a snapshot of a campaign's content. "New campaign
  from template" copies it into an ordinary campaign through Keila's own
  `Keila.Mailings.create_campaign/2`; later changes to the template do not
  reach campaigns made from it.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.ContentTemplates.{ContentTemplate, Files}
  alias Keila.Mailings
  alias Keila.Mailings.Campaign

  @max_per_project 200

  # Fields of a campaign that a template keeps. Dates, send state and the
  # project are left out on purpose.
  @campaign_fields ~w(subject preview_text text_body text_content html_body html_content
                      json_body mjml_body mjml_content data public_link_enabled
                      sender_id template_id segment_id)a
  @settings_fields ~w(type enable_wysiwyg do_not_track tracking archive_attachments)a

  @doc "Maximum number of templates of a project."
  def max_per_project, do: @max_per_project

  @doc "Lists the templates of a project and kind, sorted by name."
  @spec list_project_templates(Keila.Projects.Project.id(), atom()) :: [ContentTemplate.t()]
  def list_project_templates(project_id, kind \\ :campaign) do
    from(t in ContentTemplate,
      where: t.project_id == ^project_id and t.kind == ^kind,
      order_by: [asc: fragment("lower(?)", t.name), asc: t.inserted_at]
    )
    |> Repo.all()
  end

  @doc "Returns the template with `id` if it belongs to the project."
  @spec get_project_template(Keila.Projects.Project.id(), term()) :: ContentTemplate.t() | nil
  def get_project_template(project_id, id) do
    Repo.get_by(ContentTemplate, id: id, project_id: project_id)
  rescue
    Ecto.Query.CastError -> nil
  end

  @doc """
  Creates a template. Returns `{:error, :limit_reached}` when the project
  already has `max_per_project/0` templates.
  """
  @spec create_template(Keila.Projects.Project.id(), map()) ::
          {:ok, ContentTemplate.t()} | {:error, Ecto.Changeset.t() | :limit_reached}
  def create_template(project_id, params) do
    if count_project_templates(project_id) >= @max_per_project do
      {:error, :limit_reached}
    else
      params
      |> stringize()
      |> Map.put("project_id", project_id)
      |> Map.put_new("kind", "campaign")
      |> ContentTemplate.changeset()
      |> Repo.insert()
    end
  end

  @doc "Updates name, description or payload of a template."
  @spec update_template(ContentTemplate.t(), map()) ::
          {:ok, ContentTemplate.t()} | {:error, Ecto.Changeset.t()}
  def update_template(%ContentTemplate{} = template, params) do
    template
    |> ContentTemplate.update_changeset(params)
    |> Repo.update()
  end

  @doc "Deletes a template."
  @spec delete_template(ContentTemplate.t()) :: :ok
  def delete_template(%ContentTemplate{} = template) do
    Repo.delete!(template)
    :ok
  end

  @doc "Creates a copy of a template, named \"<name> (copy)\" by the caller."
  @spec duplicate_template(ContentTemplate.t(), String.t()) ::
          {:ok, ContentTemplate.t()} | {:error, Ecto.Changeset.t() | :limit_reached}
  def duplicate_template(%ContentTemplate{} = template, name) do
    params = %{
      "kind" => template.kind,
      "name" => name,
      "description" => template.description,
      "payload" => template.payload
    }

    create_with_files(template.project_id, params, &Files.copy(template, &1))
  end

  @doc false
  def create_with_files(project_id, params, copy_files) do
    Repo.transaction(fn ->
      case create_template(project_id, params) do
        {:ok, template} ->
          :ok = copy_files.(template)
          template

        {:error, reason} ->
          Repo.rollback(reason)
      end
    end)
  end

  # ---------------------------------------------------------------------------
  # Campaign templates
  # ---------------------------------------------------------------------------

  @doc """
  Creates a new, empty campaign template with the given editor `type` and
  layout (`template_id`). The body stays empty; the editor then shows the
  content slots of the layout.
  """
  @spec create_campaign_template(Keila.Projects.Project.id(), map()) ::
          {:ok, ContentTemplate.t()} | {:error, Ecto.Changeset.t() | :limit_reached}
  def create_campaign_template(project_id, params) do
    params = stringize(params)

    payload =
      %{
        "subject" => params["subject"],
        "template_id" => blank_to_nil(params["template_id"]),
        "settings" => %{"type" => params["type"] || "markdown"}
      }
      |> reject_nil()

    create_template(project_id, %{
      "kind" => "campaign",
      "name" => params["name"],
      "description" => params["description"],
      "payload" => payload
    })
  end

  @doc "Saves a campaign's content and files as a new template named `name`."
  @spec create_template_from_campaign(Campaign.t(), String.t(), String.t() | nil) ::
          {:ok, ContentTemplate.t()} | {:error, Ecto.Changeset.t() | :limit_reached}
  def create_template_from_campaign(%Campaign{} = campaign, name, description \\ nil) do
    params = %{
      "kind" => "campaign",
      "name" => name,
      "description" => description,
      "payload" => campaign_payload(campaign)
    }

    create_with_files(campaign.project_id, params, &Files.copy_from_campaign(campaign, &1))
  end

  @doc "Stores the content of `campaign` as the payload of `template`."
  @spec put_campaign(ContentTemplate.t(), Campaign.t(), map()) ::
          {:ok, ContentTemplate.t()} | {:error, Ecto.Changeset.t()}
  def put_campaign(%ContentTemplate{} = template, %Campaign{} = campaign, params \\ %{}) do
    params =
      params
      |> stringize()
      |> Map.take(["name", "description"])
      |> Map.put("payload", campaign_payload(campaign))

    update_template(template, params)
  end

  @doc """
  The payload of a campaign template as an unsaved `Campaign`, for the
  editor and for the preview.
  """
  @spec to_campaign(ContentTemplate.t()) :: Campaign.t()
  def to_campaign(%ContentTemplate{kind: :campaign} = template) do
    %Campaign{project_id: template.project_id, settings: %Campaign.Settings{}}
    |> Campaign.preview_changeset(campaign_params(template))
    |> Ecto.Changeset.apply_changes()
  end

  @doc """
  Creates an ordinary campaign from a campaign template, with copies of its
  files. Sender, segment and layout are only copied while they still exist
  in the project.
  """
  @spec create_campaign(ContentTemplate.t()) ::
          {:ok, Campaign.t()} | {:error, Ecto.Changeset.t()}
  def create_campaign(%ContentTemplate{kind: :campaign} = template) do
    Repo.transaction(fn ->
      case Mailings.create_campaign(template.project_id, campaign_params(template)) do
        {:ok, campaign} ->
          :ok = Files.copy_to_campaign(template, campaign)
          campaign

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  @doc "The payload of a campaign: the fields a template keeps."
  @spec campaign_payload(Campaign.t()) :: map()
  def campaign_payload(%Campaign{} = campaign) do
    settings = campaign.settings || %Campaign.Settings{}

    campaign
    |> Map.take(@campaign_fields)
    |> Map.put(:settings, Map.take(settings, @settings_fields))
    |> reject_nil()
    |> json_roundtrip()
  end

  defp campaign_params(%ContentTemplate{project_id: project_id, payload: payload}) do
    payload = payload || %{}

    settings =
      (payload["settings"] || %{})
      |> Map.take(Enum.map(@settings_fields, &to_string/1))
      |> Map.put_new("type", "markdown")

    payload
    |> Map.take(Enum.map(@campaign_fields, &to_string/1))
    |> Map.put("settings", settings)
    |> Map.put_new("subject", "")
    |> keep_existing("sender_id", &Mailings.get_project_sender(project_id, &1))
    |> keep_existing("segment_id", &Keila.Contacts.get_project_segment(project_id, &1))
    |> keep_existing("template_id", &Keila.Templates.get_project_template(project_id, &1))
  end

  defp keep_existing(params, key, lookup) do
    case params[key] do
      nil ->
        params

      id ->
        if exists?(lookup, id), do: params, else: Map.delete(params, key)
    end
  end

  defp exists?(lookup, id) do
    lookup.(id) != nil
  rescue
    _error -> false
  end

  defp count_project_templates(project_id) do
    from(t in ContentTemplate, where: t.project_id == ^project_id, select: count(t.id))
    |> Repo.one()
  end

  # Ids, enums and nested maps are stored as JSON, so read them back the same
  # way they come out of the database.
  defp json_roundtrip(map), do: map |> Jason.encode!() |> Jason.decode!()

  defp reject_nil(map), do: map |> Enum.reject(fn {_k, v} -> is_nil(v) end) |> Map.new()

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp stringize(params) when is_map(params),
    do: Map.new(params, fn {k, v} -> {to_string(k), v} end)
end
