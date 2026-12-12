defmodule Keila.ProjectExport do
  @moduledoc """
  Exports the data of one project as a ZIP file (ADR 0020).

  The file holds plain CSV files that any spreadsheet opens: contacts, emails
  (campaigns), events with one list of participants per event, and date polls
  with one list of results per poll. It is meant to take the data along, not
  to restore an instance; for that use a backup ([docs/backup.md](backup.md)).

  The file is built in memory. That is fine for the clubs and teams
  EventLetter is made for. Callers must check that the user is an
  administrator, because the file holds personal data.
  """

  alias Keila.{Contacts, Events, Mailings, Polls, Repo}

  @doc """
  Builds the ZIP file for the project and returns its name and content.

  `now` is only used for the file name and the note in the file.
  """
  @spec build(Keila.Projects.Project.t(), DateTime.t()) ::
          {:ok, {String.t(), binary()}} | {:error, term()}
  def build(%Keila.Projects.Project{} = project, now \\ DateTime.utc_now()) do
    events = Events.get_project_events(project.id, period: :all, include_archived: true)
    polls = all_polls(project.id)

    files =
      [
        {"README.txt", readme(project, now)},
        {"contacts.csv", contacts_csv(project.id)},
        {"emails.csv", campaigns_csv(project.id)},
        {"events.csv", events_csv(events)},
        {"polls.csv", polls_csv(polls)}
      ] ++
        Enum.map(events, &{"events/participants-#{&1.id}.csv", Events.participants_csv(&1)}) ++
        Enum.map(polls, &{"polls/results-#{&1.id}.csv", Polls.results_csv(&1)})

    entries = Enum.map(files, fn {name, content} -> {String.to_charlist(name), content} end)

    case :zip.create(~c"export.zip", entries, [:memory]) do
      {:ok, {_name, binary}} -> {:ok, {file_name(project, now), binary}}
      {:error, reason} -> {:error, reason}
    end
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

  defp readme(project, now) do
    """
    EventLetter export of the project "#{project.name}"
    Created: #{DateTime.to_iso8601(now)}

    contacts.csv          All contacts of the project
    emails.csv            All emails (campaigns): subject, status and dates
    events.csv            All events, also archived ones
    events/               One list of participants per event
    polls.csv             All date polls, also archived ones
    polls/                One list of results per poll

    The files are CSV files in UTF-8 with a comma as separator. Times are in
    UTC unless a column says otherwise. The file holds personal data. Keep it
    in a safe place and delete it when you no longer need it.

    This is not a backup of the instance. It does not hold images, files,
    layouts, senders or settings. To restore an instance use a backup.
    """
  end

  defp contacts_csv(project_id) do
    header = ["email", "first_name", "last_name", "data", "status", "external_id"]

    {:ok, rows} =
      Repo.transaction(
        fn ->
          project_id
          |> Contacts.stream_project_contacts(max_rows: 500)
          |> Enum.map(fn contact ->
            [
              contact.email,
              contact.first_name,
              contact.last_name,
              contact.data && Jason.encode!(contact.data),
              contact.status,
              contact.external_id
            ]
          end)
        end,
        timeout: :infinity
      )

    Events.to_csv([header | rows])
  end

  defp campaigns_csv(project_id) do
    header = ["id", "subject", "status", "created_at", "scheduled_for", "sent_at"]

    rows =
      project_id
      |> Mailings.get_project_campaigns()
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
          time(e.inserted_at)
        ]
      end)

    Events.to_csv([header | rows])
  end

  defp polls_csv(polls) do
    header = ["id", "title", "state", "closes_at", "location", "created_at"]

    rows =
      Enum.map(polls, fn p ->
        [p.id, p.title, p.state, time(p.closes_at), p.location, time(p.inserted_at)]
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
