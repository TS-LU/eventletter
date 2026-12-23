defmodule Keila.ProjectExport do
  @moduledoc """
  Exports the data of one project as a ZIP file (ADR 0020).

  The file holds plain CSV files that any spreadsheet opens: contacts, emails
  (campaigns), events with one list of participants per event, and date polls
  with one list of results per poll. Answers to open date polls are left out;
  the note in the file says so. It is meant to take the data along, not
  to restore an instance; for that use a backup ([docs/backup.md](backup.md)).

  The files are written one after another into a private folder and packed
  there, so their size does not add up in memory. Callers must check that the user is an
  administrator, because the file holds personal data.
  """

  alias Keila.{Contacts, Events, Mailings, Polls, Repo}

  require Logger

  @folder_prefix "eventletter-export-"
  @stale_seconds 3600

  @doc """
  Builds the ZIP file for the project and returns its name and content.

  `now` is only used for the file name and the note in the file.
  """
  @spec build(Keila.Projects.Project.t(), DateTime.t()) ::
          {:ok, {String.t(), binary()}} | {:error, term()}
  def build(%Keila.Projects.Project{} = project, now \\ DateTime.utc_now()) do
    with_file(project, now, fn name, path -> {:ok, {name, File.read!(path)}} end)
  end

  @doc """
  Builds the ZIP file on disk and passes its name and path to `fun`. The file
  and the CSV files are removed when `fun` returns or fails.
  """
  @spec with_file(Keila.Projects.Project.t(), DateTime.t(), (String.t(), Path.t() -> result)) ::
          result | {:error, term()}
        when result: term()
  def with_file(%Keila.Projects.Project{} = project, now, fun) do
    random = 16 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
    folder = Path.join(System.tmp_dir!(), @folder_prefix <> random)
    content = Path.join(folder, "content")
    zip = Path.join(folder, "export.zip")

    File.mkdir!(folder)

    try do
      # The folder is closed to others before any data is written into it.
      File.chmod!(folder, 0o700)

      with {:ok, names} <- safe_write_files(project, now, content),
           {:ok, _} <-
             :zip.create(String.to_charlist(zip), names, cwd: String.to_charlist(content)) do
        fun.(file_name(project, now), zip)
      end
    after
      File.rm_rf(folder)
    end
  end

  @doc false
  def cleanup_on_start do
    tmp = System.tmp_dir!()
    now = System.os_time(:second)
    remove_stale_folders(tmp, now)

    pending = Enum.filter(list(tmp), &String.starts_with?(&1, @folder_prefix))

    if pending != [] do
      :timer.apply_after((@stale_seconds + 1) * 1000, __MODULE__, :retry_cleanup, [tmp, pending])
    end

    :ok
  rescue
    _ -> Logger.warning("ProjectExport: could not schedule cleanup")
  end

  @doc false
  def retry_cleanup(tmp, names) do
    with {:ok, current} <- File.ls(tmp) do
      sweep(tmp, Enum.filter(current, &(&1 in names)), System.os_time(:second))
    end
  end

  @doc """
  Removes export folders older than one hour, which only exist if the
  application stopped while an export was built.
  """
  @spec remove_stale_folders(Path.t() | nil, integer()) :: :ok
  def remove_stale_folders(tmp \\ nil, now \\ System.os_time(:second)) do
    tmp = tmp || System.tmp_dir!()

    sweep(tmp, list(tmp), now)
  end

  defp sweep(tmp, names, now) do
    for name <- names, String.starts_with?(name, @folder_prefix) do
      path = Path.join(tmp, name)

      # `lstat` does not follow a link someone else may have put there.
      case File.lstat(path, time: :posix) do
        {:ok, %{type: :directory, mtime: mtime}} when now - mtime > @stale_seconds ->
          File.rm_rf(path)

        _ ->
          :ok
      end
    end

    :ok
  rescue
    # The start of the application does not depend on a temporary folder.
    error ->
      Logger.warning("ProjectExport: old export folders not removed: #{Exception.message(error)}")
      :ok
  end

  defp list(folder) do
    case File.ls(folder) do
      {:ok, names} -> names
      {:error, _} -> []
    end
  end

  defp safe_write_files(project, now, folder) do
    {:ok, write_files(project, now, folder)}
  rescue
    error in File.Error -> {:error, error.reason}
  end

  defp write_files(project, now, folder) do
    events = Events.get_project_events(project.id, period: :all, include_archived: true)
    polls = all_polls(project.id)
    open = Polls.Open.answers_kept(polls)
    {open_polls, invited_polls} = Enum.split_with(polls, &is_map_key(open, &1.id))

    files =
      [
        {"README.txt", fn -> readme(project, now, open_polls != []) end},
        {"contacts.csv", &contacts_csv(project.id, &1)},
        {"emails.csv", fn -> campaigns_csv(project.id) end},
        {"events.csv", fn -> events_csv(events) end},
        {"polls.csv", fn -> polls_csv(polls) end}
      ] ++
        Enum.map(events, fn event ->
          {"events/participants-#{event.id}.csv", fn -> Events.participants_csv(event) end}
        end) ++
        Enum.map(invited_polls, fn poll ->
          {"polls/results-#{poll.id}.csv", fn -> Polls.results_csv(poll) end}
        end)

    Enum.map(files, fn {name, content} ->
      path = Path.join(folder, name)
      File.mkdir_p!(Path.dirname(path))

      if is_function(content, 1),
        do: File.open!(path, [:write, :binary], content),
        else: File.write!(path, content.())

      String.to_charlist(name)
    end)
  end

  @doc "File name of the export, without a path."
  @spec file_name(Keila.Projects.Project.t(), DateTime.t()) :: String.t()
  def file_name(project, now) do
    slug =
      project.name
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/u, "-")
      |> String.trim("-")
      |> String.slice(0, 40)

    slug = if slug == "", do: "project", else: slug
    "eventletter-#{slug}-#{Date.to_iso8601(DateTime.to_date(now))}.zip"
  end

  defp readme(project, now, open_polls?) do
    """
    EventLetter export of the project "#{project.name}"
    Created: #{DateTime.to_iso8601(now)}

    contacts.csv          All contacts of the project
    emails.csv            All emails (campaigns): subject, status and dates
    events.csv            All events, also archived ones
    events/               One list of participants per event
    polls.csv             All date polls, also archived ones
    polls/                One list of results per poll
    #{if open_polls?, do: open_polls_note()}
    The files are CSV files in UTF-8 with a comma as separator. Times are in
    UTC unless a column says otherwise. The file holds personal data. Keep it
    in a safe place and delete it when you no longer need it.

    This is not a backup of the instance. It does not hold images, files,
    layouts, senders or settings. To restore an instance use a backup.
    """
  end

  defp open_polls_note do
    """

    The answers to polls that everybody with the link can answer are not in this
    file. They are deleted some time after the poll, and a copy here would stay.
    polls.csv lists these polls with their title and times.
    """
  end

  # Contacts are written row by row, as a project can have very many.
  defp contacts_csv(project_id, file) do
    header = ["email", "first_name", "last_name", "data", "status", "external_id"]
    IO.binwrite(file, Events.to_csv([header]))

    {:ok, :ok} =
      Repo.transaction(
        fn ->
          project_id
          |> Contacts.stream_project_contacts(max_rows: 500)
          |> Enum.each(fn contact ->
            row = [
              contact.email,
              contact.first_name,
              contact.last_name,
              contact.data && Jason.encode!(contact.data),
              contact.status,
              contact.external_id
            ]

            IO.binwrite(file, Events.to_csv([row]))
          end)
        end,
        timeout: :infinity
      )
  end

  defp campaigns_csv(project_id) do
    import Ecto.Query, only: [from: 2]

    header = ["id", "subject", "status", "created_at", "scheduled_for", "sent_at"]

    rows =
      from(c in Mailings.Campaign,
        where: c.project_id == ^project_id,
        order_by: [desc: c.updated_at],
        select: map(c, [:id, :subject, :inserted_at, :scheduled_for, :sent_at])
      )
      |> Repo.all()
      |> Enum.map(fn c ->
        [
          c.id,
          c.subject,
          campaign_status(c),
          time(c.inserted_at),
          time(c.scheduled_for),
          time(c.sent_at)
        ]
      end)

    Events.to_csv([header | rows])
  end

  defp campaign_status(%{sent_at: %DateTime{}}), do: "sent"
  defp campaign_status(%{scheduled_for: %DateTime{}}), do: "scheduled"
  defp campaign_status(_), do: "draft"

  defp events_csv(events) do
    header = [
      "id",
      "title",
      "type",
      "state",
      "starts_at",
      "time_zone",
      "location",
      "online_meeting_url",
      "created_at"
    ]

    rows =
      Enum.map(events, fn e ->
        [
          e.id,
          e.title,
          e.type && e.type.name,
          e.state,
          time(e.starts_at),
          e.time_zone,
          e.location,
          e.online_meeting_url,
          time(e.inserted_at)
        ]
      end)

    Events.to_csv([header | rows])
  end

  defp polls_csv(polls) do
    header = ["id", "title", "state", "closes_at", "location", "online_meeting_url", "created_at"]

    rows =
      Enum.map(polls, fn p ->
        [
          p.id,
          p.title,
          p.state,
          time(p.closes_at),
          p.location,
          p.online_meeting_url,
          time(p.inserted_at)
        ]
      end)

    Events.to_csv([header | rows])
  end

  defp all_polls(project_id) do
    Polls.list_project_polls(project_id) ++ Polls.list_project_polls(project_id, archived: true)
  end

  defp time(nil), do: nil
  defp time(%DateTime{} = value), do: DateTime.to_iso8601(value)
  defp time(%NaiveDateTime{} = value), do: NaiveDateTime.to_iso8601(value)
end
