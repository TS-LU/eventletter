# Extra data for the documentation screenshots, on top of the demo data.
# Used by dev/screenshots.sh. Everything here is invented; nothing is sent.
import Ecto.Query

alias Keila.{ContentTemplates, Events, Mailings, Polls, Repo}
alias Keila.Events.Reminders
alias Keila.Mailings.CampaignAttachments

project = Repo.one!(from(p in Keila.Projects.Project, where: p.name == "Example Club"))

campaigns = Mailings.get_project_campaigns(project.id)
campaign = fn subject -> Enum.find(campaigns, &(&1.subject == subject)) end
draft = campaign.("News of December")
welcome = campaign.("Welcome to the Example Club")

pdf = Path.join(System.tmp_dir!(), "Club-calendar.pdf")
File.write!(pdf, "%PDF-1.4\n" <> String.duplicate("% Club calendar\n", 400) <> "%%EOF\n")
{:ok, _} = CampaignAttachments.add(draft, %{path: pdf, filename: "Club-calendar.pdf"})

for {source, name, description} <- [
      {draft, "Monthly newsletter", "News from the committee and the dates of the month"},
      {welcome, "Welcome letter", "For new members and friends of the club"}
    ] do
  {:ok, _} = ContentTemplates.create_template_from_campaign(source, name, description)
end

events = Events.get_project_events(project.id, period: :all)
event = Enum.find(events, &(&1.title == "Committee meeting"))

{:ok, event} =
  Events.update_event(
    event,
    %{
      "description" => "Agenda: summer party, new members, club trip.",
      "invitation_text" => "Dear members,\n\nwe meet in the club house. The agenda is attached."
    },
    :system
  )

{:ok, _} = Reminders.add_rule(event, %{kind: :before_event, offset_hours: 48})

campaign = Repo.get!(Keila.Mailings.Campaign, welcome.id)
[poll] = Polls.list_project_polls(project.id)

open? = fn participants -> Enum.find(participants, &is_nil(&1.replied_at)) end
invited = events |> Enum.find(&(&1.title == "Weekly rehearsal of the choir"))
reply_url = invited |> Events.get_event_participants() |> open?.() |> Events.reply_url()

answer_url =
  poll.id
  |> Polls.get_poll()
  |> Polls.get_poll_participants()
  |> Enum.find(&is_nil(&1.answered_at))
  |> Polls.answer_url()

ids = %{
  project: project.id,
  draft: draft.id,
  sent: campaign.id,
  event: event.id,
  poll: poll.id
}

urls = %{reply: URI.parse(reply_url).path, answer: URI.parse(answer_url).path}
values = Map.new(Map.merge(ids, urls), fn {k, v} -> {k, to_string(v)} end)

IO.puts("SCREENSHOT_IDS " <> Jason.encode!(values))
