defmodule Keila.ProjectOverview do
  @moduledoc """
  Short figures for the cards of the project list: theme, number of
  contacts, the next event and the email sent last.
  """
  use Keila.Repo

  alias Keila.{Contacts, Events, Themes}
  alias Keila.Mailings.Campaign

  @type summary :: %{
          theme: Themes.Theme.t(),
          contacts: non_neg_integer(),
          next_event: Events.Event.t() | nil,
          last_campaign: %{subject: String.t() | nil, sent_at: DateTime.t()} | nil
        }

  @doc "Figures of each project, keyed by project id."
  @spec summaries([Keila.Projects.Project.t()], DateTime.t()) :: %{any() => summary()}
  def summaries(projects, now \\ DateTime.utc_now()) do
    ids = Enum.map(projects, & &1.id)

    settings =
      from(s in Themes.ThemeSettings, where: s.project_id in ^ids)
      |> Repo.all()
      |> Map.new(&{&1.project_id, &1})

    contacts =
      from(c in Contacts.Contact,
        where: c.project_id in ^ids,
        group_by: c.project_id,
        select: {c.project_id, count(c.id)}
      )
      |> Repo.all()
      |> Map.new()

    events = Events.next_events_by_project(ids, now)

    campaigns =
      from(c in Campaign,
        where: c.project_id in ^ids and not is_nil(c.sent_at),
        distinct: c.project_id,
        order_by: [desc: c.sent_at, desc: c.id],
        select: {c.project_id, %{subject: c.subject, sent_at: c.sent_at}}
      )
      |> Repo.all()
      |> Map.new()

    Map.new(ids, fn id ->
      {id,
       %{
         theme: Themes.preview_theme(id, settings[id] || %Themes.ThemeSettings{project_id: id}),
         contacts: Map.get(contacts, id, 0),
         next_event: events[id],
         last_campaign: campaigns[id]
       }}
    end)
  end
end
