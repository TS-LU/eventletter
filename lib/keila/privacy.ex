defmodule Keila.Privacy do
  @moduledoc """
  Privacy by default for the open registration of events (ADR 0032).

  The protections cannot be switched off. A project can open its registration
  only when it names who is responsible for the data and which authority
  supervises; the purpose of the organisation decides whether the form asks for
  an explicit consent to special categories of data (Art. 9 GDPR); data are
  deleted after a retention period.
  """
  use Keila.Repo
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.ProjectSettings
  alias Keila.ProjectSettings.Settings
  alias Keila.Privacy.LogEntry

  # Version of the fixed texts of the consent. Raise it when a text changes, so
  # that a stored consent names the wording that the person saw.
  @consent_version "2026-12-13"
  @default_retention_months 3

  @doc "Version of the consent texts that are shown now."
  @spec consent_version() :: String.t()
  def consent_version, do: @consent_version

  @doc "Months after an event that its registrations are kept, unless the project says otherwise."
  @spec default_retention_months() :: pos_integer()
  def default_retention_months, do: @default_retention_months

  @doc "Name, address and email of the controller in one line, for the notices."
  @spec controller_line(Settings.t()) :: String.t()
  def controller_line(%Settings{} = settings) do
    [settings.data_controller, settings.data_controller_address, settings.data_controller_email]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(", ")
  end

  @doc """
  Where people write about their data: the data protection officer if there is
  one, otherwise the email address of the controller.
  """
  @spec contact(Settings.t()) :: String.t() | nil
  def contact(%Settings{} = settings),
    do: (settings.dpo_appointed && settings.dpo_contact) || settings.data_controller_email

  @doc "Days after which a deleted entry is gone from the backups of this instance."
  @spec backup_days() :: pos_integer()
  def backup_days, do: Application.get_env(:keila, :backup_keep_days, 7)

  @doc "The purposes that make a participation a special category of data."
  @spec purposes() :: [String.t()]
  defdelegate purposes(), to: Settings

  @doc "Name of a purpose, as shown in forms."
  @spec purpose_label(String.t()) :: String.t()
  def purpose_label("political"), do: dgettext("eventletter", "Political")
  def purpose_label("religious"), do: dgettext("eventletter", "Religious")
  def purpose_label("ideological"), do: dgettext("eventletter", "Ideological or philosophical")
  def purpose_label("trade_union"), do: dgettext("eventletter", "Trade union")

  def purpose_label("other_special"),
    do: dgettext("eventletter", "Other special categories (for example health or origin)")

  @doc "The purposes with their names, for checkboxes."
  @spec purpose_options() :: [{String.t(), String.t()}]
  def purpose_options, do: Enum.map(Settings.purposes(), &{&1, purpose_label(&1)})

  @doc "Months that the data of an event are kept after it ended."
  @spec retention_months(Settings.t() | Keila.Projects.Project.id()) :: pos_integer()
  def retention_months(%Settings{retention_months: months}) when is_integer(months), do: months
  def retention_months(%Settings{}), do: @default_retention_months

  def retention_months(project_id),
    do: project_id |> ProjectSettings.get_or_new() |> retention_months()

  @doc """
  Whether the form asks for an explicit consent (Art. 9 GDPR). It does for
  every purpose that is set, and it is never pre-ticked.
  """
  @spec art9_required?(Settings.t() | Keila.Projects.Project.id()) :: boolean()
  def art9_required?(%Settings{organisation_purposes: purposes}), do: purposes not in [nil, []]

  def art9_required?(project_id),
    do: project_id |> ProjectSettings.get_or_new() |> art9_required?()

  @doc "Whether the question about the purpose of the organisation was answered."
  @spec purpose_answered?(Settings.t()) :: boolean()
  def purpose_answered?(%Settings{purpose_set_at: at}), do: not is_nil(at)

  @doc """
  What is missing before the open registration may be switched on, as a list
  of field names. An empty list means that the project is ready.
  """
  @spec missing(Settings.t() | Keila.Projects.Project.id()) :: [atom()]
  def missing(%Settings{} = settings) do
    [
      {:data_controller, present?(settings.data_controller)},
      {:data_controller_address, present?(settings.data_controller_address)},
      {:data_controller_email, present?(settings.data_controller_email)},
      {:supervisory_authority, present?(settings.supervisory_authority)},
      {:organisation_purposes, purpose_answered?(settings)},
      {:dpo_contact, not settings.dpo_appointed or present?(settings.dpo_contact)}
    ]
    |> Enum.reject(fn {_field, ok?} -> ok? end)
    |> Enum.map(fn {field, _} -> field end)
  end

  def missing(project_id), do: project_id |> ProjectSettings.get_or_new() |> missing()

  @doc "Whether the open registration may be switched on."
  @spec ready?(Settings.t() | Keila.Projects.Project.id()) :: boolean()
  def ready?(settings_or_project), do: missing(settings_or_project) == []

  defp present?(value), do: is_binary(value) and String.trim(value) != ""

  @doc """
  Saves the privacy fields of a project and writes down who changed the
  purpose of the organisation or the retention period.

  The purposes arrive as a list; the entry `"none"` stands for "none of
  these" and is stored as an empty list, so that "answered with none" can be
  told from "not answered yet".
  """
  @spec save(Keila.Projects.Project.id(), map(), map()) ::
          {:ok, Settings.t()} | {:error, Ecto.Changeset.t()}
  def save(project_id, params, user) do
    params = normalize_purposes(params)

    ProjectSettings.locked(project_id, fn ->
      old = ProjectSettings.get_or_new(project_id)

      with {:ok, new} <- ProjectSettings.update(project_id, stamp(params, old, user)) do
        log_changes(project_id, user, old, new)
        {:ok, new}
      end
    end)
  end

  defp normalize_purposes(%{"organisation_purposes" => list} = params) when is_list(list) do
    purposes = Enum.filter(list, &(&1 in Settings.purposes()))

    # "None" cannot be combined with a purpose: the purpose wins.
    Map.put(params, "organisation_purposes", purposes)
  end

  defp normalize_purposes(params), do: params

  # Who changed it is in the log.
  defp stamp(%{"organisation_purposes" => _} = params, _old, _user),
    do: Map.put(params, "purpose_set_at", DateTime.utc_now() |> DateTime.truncate(:second))

  defp stamp(params, _old, _user), do: params

  defp log_changes(project_id, user, old, new) do
    if not is_nil(new.purpose_set_at) and
         (is_nil(old.purpose_set_at) or old.organisation_purposes != new.organisation_purposes) do
      # "Not answered yet" is not the same as "none of these".
      before = if is_nil(old.purpose_set_at), do: nil, else: old.organisation_purposes
      log(project_id, user, "purposes", before, new.organisation_purposes)
    end

    if old.retention_months != new.retention_months do
      log(project_id, user, "retention", old.retention_months, new.retention_months)
    end

    :ok
  end

  @doc "Writes a change into the privacy log."
  @spec log(Keila.Projects.Project.id(), map() | nil, String.t(), term(), term()) :: LogEntry.t()
  def log(project_id, user, action, old, new) do
    Repo.insert!(%LogEntry{
      project_id: project_id,
      user_id: user && user.id,
      user_email: user && user.email,
      action: action,
      old_value: render_value(old),
      new_value: render_value(new)
    })
  end

  defp render_value(nil), do: nil
  defp render_value(list) when is_list(list), do: Enum.join(list, ",")
  defp render_value(value), do: to_string(value)

  @doc "The latest entries of the privacy log of a project, newest first."
  @spec list_log(Keila.Projects.Project.id(), pos_integer()) :: [LogEntry.t()]
  def list_log(project_id, limit \\ 50) do
    from(e in LogEntry,
      where: e.project_id == ^project_id,
      order_by: [desc: e.inserted_at, desc: e.id],
      limit: ^limit
    )
    |> Repo.all()
  end
end
