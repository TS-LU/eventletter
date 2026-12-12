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
    Map.new(projects, fn %{id: id} ->
      {id,
       %{
         theme: Themes.get_theme(id),
         contacts: Contacts.get_project_contacts_count(id),
         next_event: Events.get_next_event(id, now),
         last_campaign: last_sent_campaign(id)
       }}
    end)
  end

  defp last_sent_campaign(project_id) do
    from(c in Campaign,
      where: c.project_id == ^project_id and not is_nil(c.sent_at),
      order_by: [desc: c.sent_at],
      limit: 1,
      select: %{subject: c.subject, sent_at: c.sent_at}
    )
    |> Repo.one()
  end
end
