defmodule Keila.ContentTemplates.FromDrafts do
  @moduledoc """
  Turns unsent draft campaigns into campaign templates (ADR 0010).

  Clubs often kept reusable texts as drafts with a marker in the subject,
  for example "TEMPLATE General meeting [DATE]". This module converts such
  drafts generically: the organiser (or an operator through
  `mix eventletter.templates.from_drafts`) picks the drafts and an optional
  prefix to remove. No club-specific data lives in code or migrations.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.ContentTemplates
  alias Keila.Mailings
  alias Keila.Mailings.Campaign

  @doc """
  Unsent, unscheduled campaigns of a project, sorted by subject. With a
  `prefix`, only drafts whose subject starts with it (ignoring case).
  """
  @spec drafts(Keila.Projects.Project.id(), String.t() | nil) :: [Campaign.t()]
  def drafts(project_id, prefix \\ nil) do
    from(c in Campaign,
      where: c.project_id == ^project_id and is_nil(c.sent_at) and is_nil(c.scheduled_for),
      order_by: [asc: fragment("lower(?)", c.subject), asc: c.inserted_at]
    )
    |> Repo.all()
    |> Enum.filter(&has_prefix?(&1.subject, prefix))
  end

  @doc """
  The name a draft gets as template: its subject without `prefix` and
  surrounding spaces or separators.
  """
  @spec strip_prefix(String.t() | nil, String.t() | nil) :: String.t()
  def strip_prefix(subject, prefix) do
    subject = String.trim(subject || "")

    if has_prefix?(subject, prefix) and blank?(prefix) == false do
      subject
      |> String.slice(String.length(String.trim(prefix))..-1//1)
      |> String.trim_leading()
      |> String.trim_leading(":")
      |> String.trim_leading("-")
      |> String.trim()
    else
      subject
    end
  end

  @doc """
  Converts the drafts with the given ids into templates. The prefix is
  removed from the name and from the subject of the template. With
  `delete: true`, each draft is deleted after its template was created.

  Returns `{:ok, templates}` or `{:error, reason, templates_created_so_far}`.
  Drafts that are not unsent drafts of the project are skipped.
  """
  @spec convert(Keila.Projects.Project.id(), [String.t()], keyword()) ::
          {:ok, [Keila.ContentTemplates.ContentTemplate.t()]}
          | {:error, term(), [Keila.ContentTemplates.ContentTemplate.t()]}
  def convert(project_id, campaign_ids, opts \\ []) do
    prefix = Keyword.get(opts, :prefix)
    delete? = Keyword.get(opts, :delete, false)
    ids = MapSet.new(campaign_ids, &to_string/1)

    project_id
    |> drafts()
    |> Enum.filter(&MapSet.member?(ids, to_string(&1.id)))
    |> Enum.reduce_while({:ok, []}, fn campaign, {:ok, done} ->
      case convert_one(campaign, prefix, delete?) do
        {:ok, :skip} -> {:cont, {:ok, done}}
        {:ok, template} -> {:cont, {:ok, [template | done]}}
        {:error, reason} -> {:halt, {:error, reason, Enum.reverse(done)}}
      end
    end)
    |> case do
      {:ok, done} -> {:ok, Enum.reverse(done)}
      error -> error
    end
  end

  defp convert_one(campaign, prefix, delete?) do
    Repo.transaction(fn ->
      from(c in Campaign,
        where: c.id == ^campaign.id and c.project_id == ^campaign.project_id,
        where: is_nil(c.sent_at) and is_nil(c.scheduled_for),
        lock: "FOR UPDATE"
      )
      |> Repo.one()
      |> case do
        nil -> :skip
        current -> convert_locked(current, prefix, delete?)
      end
    end)
  end

  defp convert_locked(campaign, prefix, delete?) do
    name = strip_prefix(campaign.subject, prefix)
    name = if name == "", do: to_string(campaign.subject), else: name
    campaign = %{campaign | subject: strip_prefix(campaign.subject, prefix)}

    case ContentTemplates.create_template_from_campaign(campaign, name) do
      {:ok, template} ->
        if delete?,
          do: :ok = Mailings.delete_project_campaigns(campaign.project_id, [campaign.id])

        template

      {:error, reason} ->
        Repo.rollback(reason)
    end
  end

  defp has_prefix?(_subject, prefix) when prefix in [nil, ""], do: true

  defp has_prefix?(subject, prefix) do
    prefix = prefix |> String.trim() |> String.downcase()
    prefix == "" or String.starts_with?(String.downcase(String.trim(subject || "")), prefix)
  end

  defp blank?(nil), do: true
  defp blank?(value), do: String.trim(value) == ""

  @doc """
  Command line for operators, used by `mix eventletter.templates.from_drafts`
  and, in the Docker image, through `bin/keila rpc`:

      Keila.ContentTemplates.FromDrafts.cli(["--project", "np_...", "--prefix", "TEMPLATE"])

  Options: `--project ID` (required), `--prefix PREFIX`, `--apply` (without it
  nothing is changed, the drafts are only listed) and `--delete` (delete each
  draft after its template was created; only with `--apply`).
  """
  @spec cli([String.t()]) :: :ok | {:error, term()}
  def cli(args) do
    {opts, rest, invalid} =
      OptionParser.parse(args,
        strict: [project: :string, prefix: :string, apply: :boolean, delete: :boolean]
      )

    with true <- rest == [] and invalid == [],
         {:project, project_id} when is_binary(project_id) <- {:project, opts[:project]},
         %{} = project <- Keila.Projects.get_project(project_id) do
      drafts = drafts(project.id, opts[:prefix])
      IO.puts("Project #{project.id}: #{length(drafts)} draft(s)")

      Enum.each(drafts, fn draft ->
        IO.puts(
          "  #{draft.id}  #{draft.subject}  ->  #{strip_prefix(draft.subject, opts[:prefix])}"
        )
      end)

      if opts[:apply], do: apply_cli(project.id, drafts, opts), else: dry_run_cli()
    else
      nil ->
        IO.puts("Project not found.")
        {:error, :project_not_found}

      _ ->
        IO.puts("Usage: --project ID [--prefix PREFIX] [--apply] [--delete]")
        {:error, :usage}
    end
  end

  defp apply_cli(project_id, drafts, opts) do
    case convert(project_id, Enum.map(drafts, & &1.id),
           prefix: opts[:prefix],
           delete: opts[:delete] == true
         ) do
      {:ok, templates} ->
        IO.puts("Created #{length(templates)} template(s).")
        :ok

      {:error, reason, templates} ->
        IO.puts("Stopped after #{length(templates)} template(s): #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp dry_run_cli do
    IO.puts("Dry run: nothing changed. Add --apply to create the templates.")
    :ok
  end
end
