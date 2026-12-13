defmodule Keila.Demo.Seed do
  @moduledoc """
  Fills an empty database with invented data of a club, for the demo instance
  and for everybody who wants to try EventLetter with data (ADR 0021,
  [docs/demo.md](demo.md)).

  Run it on an empty database, with the settings of the instance:

      bin/keila eval "Keila.Demo.Seed.run_release()"

  It creates a normal user (not an administrator) with a project
  "Example Club": 38 contacts, groups, dossiers, layouts, three kinds of
  emails (a draft, two sent with opens and clicks, one scheduled), events with replies, a
  date poll with answers and two entries in the trash. All names are invented
  and all addresses are on `example.org`. Dates are relative to the time of the
  run. Nothing is sent: invitations and emails are not created, only their
  result.

  The login comes from `DEMO_LOGIN_EMAIL` and `DEMO_LOGIN_PASSWORD`.
  """

  alias Keila.{
    Auth,
    CampaignGroups,
    Contacts,
    Events,
    Mailings,
    Polls,
    Projects,
    ProjectSettings,
    Repo,
    Templates
  }

  alias Keila.Mailings.Message

  @default_email "demo@example.org"
  @default_password "Example-Demo-Login"

  # Answers of nine invited people to the three dates of the poll; the second
  # date suits most of them.
  @poll_answers [
    ~w(yes yes no),
    ~w(maybe yes yes),
    ~w(no yes maybe),
    ~w(yes yes maybe),
    ~w(no yes yes),
    ~w(yes maybe no),
    ~w(maybe yes no),
    ~w(yes no yes),
    ~w(no yes maybe)
  ]

  @first_names ~w(Anna Ben Clara David Elena Felix Greta Hannah Ida Jonas Klara Leon Mia Noah Olivia
                  Paul Quinn Rosa Sven Tilda Uwe Vera Wilma Xaver Yara Zoe Aron Bella Carl Dora
                  Emil Fina Gustav Hanne Ivo Jette Kai Lara Moritz Nele)
  @last_names ~w(Muster Beispiel Probe Demo Test Sample Modell Vorlage Klein Gross Alt Neu Schmal
                 Breit Hoch Tief Kurz Lang Weiss Schwarz Rot Blau Gruen Grau Braun Fern Nah Weit
                 Eng Hell Dunkel Leicht Schwer Stark Mild Rau Fein Grob Zart Flink)

  @doc """
  For `bin/keila eval`: starts the application, which migrates the database
  and creates the first administrator, creates the demo data and stops. The
  exit code is not zero when the data could not be created.
  """
  @spec run_release() :: :ok
  def run_release do
    {:ok, _} = Application.ensure_all_started(:keila)

    case run() do
      {:ok, project} ->
        IO.puts("Demo data created in the project #{project.name}")
        Application.stop(:keila)

      {:error, reason} ->
        IO.puts(:stderr, "Demo data not created: #{reason}")
        System.halt(1)
    end
  end

  @doc "Creates the demo data. Returns `{:ok, project}` or `{:error, :already_seeded}`."
  @spec run() :: {:ok, Keila.Projects.Project.t()} | {:error, :already_seeded}
  def run do
    email = System.get_env("DEMO_LOGIN_EMAIL") |> blank_to(@default_email)
    password = System.get_env("DEMO_LOGIN_PASSWORD") |> blank_to(@default_password)

    if Repo.get_by(Keila.Auth.User, email: email) do
      {:error, :already_seeded}
    else
      {:ok, Repo.transaction(fn -> seed(email, password) end, timeout: :infinity) |> elem(1)}
    end
  end

  defp seed(email, password) do
    {:ok, user} =
      Auth.create_user(
        # No language: the pages follow the browser of each visitor.
        %{email: email, password: password, given_name: "Demo"},
        skip_activation_email: true,
        url_fn: & &1
      )

    {:ok, _} = Auth.activate_user(user.id)
    {:ok, project} = Projects.create_project(user.id, %{name: "Example Club"})

    {:ok, _} =
      ProjectSettings.update(project.id, %{
        "language" => "en",
        "signature" => "Best regards,\nthe committee of the Example Club",
        "footer_text" =>
          "You get this email because you are a member or friend of the Example Club."
      })

    sender = sender!(project)
    contacts = contacts!(project)
    groups!(project)
    layouts!(project)
    campaigns!(project, sender, contacts)
    events!(project, sender, contacts)
    poll!(project, sender, contacts)
    party_dossier!(project)
    trash!(project, contacts)
    project
  end

  # ---------------------------------------------------------------------------

  defp sender!(project) do
    {:ok, sender} =
      Mailings.create_sender(project.id, %{
        name: "Example Club",
        from_email: "club@example.org",
        config: %{
          type: "smtp",
          smtp_relay: "smtp.example.invalid",
          smtp_tls_mode: "starttls",
          smtp_username: "demo",
          smtp_password: "not-a-real-password"
        }
      })

    sender
  end

  defp contacts!(project) do
    for {{first, last}, i} <- Enum.with_index(Enum.zip(@first_names, @last_names)) do
      type = if rem(i, 5) == 0, do: "friend", else: "member"
      section = Enum.at(~w(choir band theatre), rem(i, 3))

      {:ok, contact} =
        Contacts.create_contact(project.id, %{
          email: String.downcase("#{first}.#{last}") <> "@example.org",
          first_name: first,
          last_name: last,
          data: %{"type" => type, "section" => section}
        })

      contact
    end
  end

  defp groups!(project) do
    for {name, filter} <- [
          {"Members", %{"data.type" => "member"}},
          {"Friends of the club", %{"data.type" => "friend"}},
          {"Choir", %{"data.section" => "choir"}},
          {"Band", %{"data.section" => "band"}},
          {"Theatre group", %{"data.section" => "theatre"}}
        ] do
      {:ok, _} = Contacts.create_segment(project.id, %{name: name, filter: filter})
    end
  end

  defp layouts!(project) do
    for name <- ["Club letter", "Short note"] do
      {:ok, _} =
        Templates.create_template(project.id, %{
          "name" => name,
          "type" => "hybrid",
          "styles" => "body { font-family: sans-serif; }"
        })
    end
  end

  defp campaigns!(project, sender, contacts) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    {:ok, draft} =
      Mailings.create_campaign(project.id, %{
        subject: "News of December",
        text_body: "Dear {{ contact.first_name }},\n\nthe news of December follow here.",
        settings: %{type: :markdown},
        sender_id: sender.id
      })

    {:ok, concert} =
      Mailings.create_campaign(project.id, %{
        subject: "Thank you for the autumn concert",
        text_body:
          "Dear {{ contact.first_name }},\n\nthank you for coming to the autumn concert.",
        settings: %{type: :markdown},
        sender_id: sender.id
      })

    {:ok, welcome} =
      Mailings.create_campaign(project.id, %{
        subject: "Welcome to the Example Club",
        text_body: "Dear {{ contact.first_name }},\n\nwelcome, we are glad to have you.",
        settings: %{type: :markdown},
        sender_id: sender.id
      })

    {:ok, scheduled} =
      Mailings.create_campaign(project.id, %{
        subject: "Opening of the new season",
        text_body: "Dear {{ contact.first_name }},\n\nthe new season starts soon.",
        settings: %{type: :markdown},
        sender_id: sender.id
      })

    {:ok, _} =
      Mailings.schedule_campaign(scheduled.id, %{
        "scheduled_for" => DateTime.add(now, 10 * 86_400, :second)
      })

    sent!(concert, sender, contacts, DateTime.add(now, -5 * 86_400, :second), 0.7, 0.25)

    sent!(
      welcome,
      sender,
      Enum.take(contacts, 12),
      DateTime.add(now, -21 * 86_400, :second),
      0.8,
      0.4
    )

    {:ok, dossier1} = CampaignGroups.create_group(project.id, %{name: "Concerts"})
    {:ok, dossier2} = CampaignGroups.create_group(project.id, %{name: "Club life"})
    {:ok, _} = CampaignGroups.set_campaigns(dossier1, [concert.id])
    {:ok, _} = CampaignGroups.set_campaigns(dossier2, [welcome.id, draft.id])
  end

  # Marks a campaign as sent and records the results of the delivery. No email
  # is created or sent.
  defp sent!(campaign, sender, contacts, at, open_rate, click_rate) do
    campaign |> Ecto.Changeset.change(sent_at: at) |> Repo.update!()
    total = length(contacts)

    contacts
    |> Enum.with_index()
    |> Enum.each(fn {contact, i} ->
      opened? = i < round(total * open_rate)
      clicked? = i < round(total * click_rate)
      unsubscribed? = i == total - 1 and total > 20

      Repo.insert!(%Message{
        project_id: campaign.project_id,
        campaign_id: campaign.id,
        contact_id: contact.id,
        sender_id: sender.id,
        recipient_email: contact.email,
        recipient_name: "#{contact.first_name} #{contact.last_name}",
        subject: campaign.subject,
        status: :sent,
        sent_at: at,
        opened_at: if(opened?, do: DateTime.add(at, 600 + i * 90, :second)),
        clicked_at: if(clicked?, do: DateTime.add(at, 900 + i * 90, :second)),
        unsubscribed_at: if(unsubscribed?, do: DateTime.add(at, 3600, :second))
      })
    end)
  end

  defp events!(project, sender, contacts) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    {:ok, rehearsal_type} =
      Events.create_type(project.id, %{"name" => "Rehearsal", "reply_mode" => "opt_out"})

    {:ok, meeting_type} =
      Events.create_type(project.id, %{"name" => "Committee meeting", "reply_mode" => "opt_in"})

    {:ok, party_type} =
      Events.create_type(project.id, %{"name" => "Party", "reply_mode" => "explicit"})

    rehearsal =
      event!(project, sender, rehearsal_type, "Weekly rehearsal of the choir", now, 3, 19)

    meeting = event!(project, sender, meeting_type, "Committee meeting", now, 10, 20)
    past = event!(project, sender, party_type, "Autumn concert", now, -14, 19)

    {:ok, _draft} =
      Events.create_event(project.id, %{
        "title" => "Summer party",
        "type_id" => party_type.id,
        "starts_at" =>
          DateTime.add(now, 60 * 86_400, :second) |> Map.merge(%{hour: 14, minute: 0, second: 0}),
        "time_zone" => "Europe/Luxembourg",
        "location" => "Club house"
      })

    invite!(rehearsal, Enum.take(contacts, 14), accept: 9, decline: 3)
    invite!(meeting, Enum.slice(contacts, 0, 8), accept: 5, decline: 1)
    invite!(past, Enum.take(contacts, 20), accept: 15, decline: 2)
  end

  defp at(now, days, hour) do
    now
    |> DateTime.add(days * 86_400, :second)
    |> Map.merge(%{hour: hour, minute: 0, second: 0})
  end

  defp event!(project, sender, type, title, now, days, hour) do
    starts_at = at(now, days, hour)

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => title,
        "type_id" => type.id,
        "sender_id" => sender.id,
        "starts_at" => starts_at,
        "time_zone" => "Europe/Luxembourg",
        "location" => "Club house, Main street 1"
      })

    event
  end

  # Adds the invited people, marks the event as published as if the invitations
  # had gone out, and records replies. Nothing is sent.
  defp invite!(event, contacts, replies) do
    {:ok, _} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)

    event
    |> Ecto.Changeset.change(
      state: :published,
      invitations_sent_at: DateTime.utc_now() |> DateTime.truncate(:second)
    )
    |> Repo.update!()

    participants = Events.get_event_participants(event)

    actions = Enum.flat_map(replies, fn {action, n} -> List.duplicate(action, n) end)

    participants
    |> Enum.zip(actions)
    |> Enum.each(fn {participant, action} ->
      {:ok, _} = Events.reply(participant, action, actor: {:user, "demo"})
    end)
  end

  defp poll!(project, sender, contacts) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Date of the summer party",
        "location" => "Club house",
        "time_zone" => "Europe/Luxembourg",
        "sender_id" => sender.id,
        "closes_at" => at(now, 7, 20),
        "options" => for(d <- [58, 59, 65], do: %{"starts_at" => at(now, d, 17)})
      })

    {:ok, poll} = Polls.open_poll(Polls.get_poll(poll.id))
    {:ok, _} = Polls.add_participants(poll, contacts |> Enum.take(12) |> Enum.map(& &1.id))
    poll = Polls.get_poll(poll.id)
    option_ids = Enum.map(poll.options, & &1.id)

    poll
    |> Polls.get_poll_participants()
    |> Enum.take(9)
    |> Enum.zip(@poll_answers)
    |> Enum.each(fn {participant, row} ->
      answers =
        option_ids
        |> Enum.zip(row)
        |> Map.new(fn {id, answer} -> {to_string(id), answer} end)

      {:ok, _} = Polls.answer_all(participant, answers)
    end)
  end

  # One dossier with an event and a date poll next to an email draft.
  defp party_dossier!(project) do
    {:ok, dossier} = CampaignGroups.create_group(project.id, %{name: "Summer party"})

    events = Events.get_project_events(project.id, period: :all)
    party = Enum.find(events, &(&1.title == "Summer party"))
    {:ok, _} = CampaignGroups.set_events(dossier, [party.id])

    {:ok, _} =
      CampaignGroups.set_polls(dossier, Enum.map(Polls.list_project_polls(project.id), & &1.id))

    drafts =
      Enum.filter(Mailings.get_project_campaigns(project.id), &(&1.subject == "News of December"))

    {:ok, _} = CampaignGroups.set_campaigns(dossier, Enum.map(drafts, & &1.id))
  end

  defp trash!(project, contacts) do
    removed = Enum.slice(contacts, -2, 2)

    :ok =
      Contacts.delete_project_contacts(project.id,
        filter: %{"id" => %{"$in" => Enum.map(removed, & &1.id)}}
      )

    {:ok, old} =
      Mailings.create_campaign(project.id, %{
        subject: "Old draft: choir trip",
        text_body: "Draft of an old idea.",
        settings: %{type: :markdown}
      })

    Mailings.delete_campaign(old.id)
    :ok
  end

  defp blank_to(value, default) when value in [nil, ""], do: default
  defp blank_to(value, _default), do: value
end
