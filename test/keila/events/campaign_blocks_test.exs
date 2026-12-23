defmodule Keila.Events.CampaignBlocksTest do
  use Keila.DataCase, async: true

  import Keila.EventsTestHelper

  alias Keila.Events
  alias Keila.Events.CampaignBlocks
  alias Keila.Mailings
  alias KeilaWeb.CampaignEventBlocks.Content

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    campaign = insert!(:mailings_campaign, project_id: project.id)
    %{user: user, project: project, campaign: campaign}
  end

  defp event!(project, attrs \\ %{}) do
    {:ok, event} =
      Events.create_event(
        project.id,
        Map.merge(
          %{
            "title" => "Autumn walk",
            "starts_at" => "2031-06-01T10:00:00Z",
            "ends_at" => "2031-06-01T12:00:00Z",
            "time_zone" => "Europe/Luxembourg",
            "location" => "Town hall",
            "language" => "en"
          },
          attrs
        )
      )

    event
  end

  defp public_event!(project, attrs \\ %{}) do
    privacy_ready!(project)
    sender = insert!(:mailings_sender, project_id: project.id)
    params = %{"visibility" => "public", "sender_id" => sender.id}

    {:ok, event} =
      project |> event!(Map.merge(params, attrs)) |> Events.open_registration(:system)

    event
  end

  defp insert_block(campaign, event) do
    button = CampaignBlocks.button(event)
    CampaignBlocks.record(campaign.id, event, button)
    %{content: text} = Content.build(event, button, :markdown)
    %{campaign | text_body: "Hello\n\n" <> text}
  end

  # The reasons that apply when the campaign is sent at `at`
  defp warnings(campaign, at \\ DateTime.utc_now()) do
    for {block, event} <- CampaignBlocks.list(campaign),
        CampaignBlocks.mentioned?(campaign, block),
        {reason, from} <- CampaignBlocks.reasons(block, event),
        is_nil(from) or DateTime.compare(from, at) != :gt,
        do: reason
  end

  describe "button/2" do
    test "leads to the registration while it is open", %{project: project} do
      event = public_event!(project, %{"external_url" => "https://example.org"})
      assert {:register, url} = CampaignBlocks.button(event)
      assert url =~ "/register/#{event.public_key}"
    end

    test "leads to the link of the event otherwise", %{project: project} do
      event = event!(project, %{"external_url" => "https://example.org/walk"})
      assert CampaignBlocks.button(event) == {:link, "https://example.org/walk"}
    end

    test "says why there is none", %{project: project} do
      assert CampaignBlocks.button(event!(project)) == {:none, :draft}

      {invited, _} = published_event!(project)
      assert CampaignBlocks.button(invited) == {:none, :invited}

      closed = public_event!(project, %{"reply_deadline" => "2031-05-01T10:00:00Z"})
      assert {:register, _} = CampaignBlocks.button(closed)
      assert CampaignBlocks.button(closed, ~U[2031-05-02 10:00:00Z]) == {:none, :closed}

      full = public_event!(project, %{"capacity" => "1"})
      contact = insert!(:contact, project_id: project.id)
      {:ok, _} = Events.add_participants(full, [contact.id], :system)

      Keila.Repo.update_all(
        from(p in Keila.Events.Participant, where: p.event_id == ^full.id),
        set: [state: :accepted]
      )

      assert CampaignBlocks.button(full) == {:none, :full}
    end
  end

  test "lists the next 50 events that are not cancelled", %{project: project} do
    cancelled = public_event!(project)
    {:ok, _} = Events.cancel_event(cancelled, :system)
    event!(project, %{"starts_at" => "2020-06-01T10:00:00Z", "ends_at" => nil})
    for _ <- 1..50, do: event!(project)

    assert {events, false} = CampaignBlocks.insertable(project.id)
    assert length(events) == 50
    refute Enum.any?(events, &(&1.id == cancelled.id))

    event!(project)
    assert {events, true} = CampaignBlocks.insertable(project.id)
    assert length(events) == 50
  end

  describe "warnings" do
    test "none while nothing has changed", %{project: project, campaign: campaign} do
      assert campaign |> insert_block(public_event!(project)) |> warnings() == []
    end

    test "when the date or the place has changed", %{project: project, campaign: campaign} do
      event = event!(project)
      campaign = insert_block(campaign, event)
      {:ok, event} = Events.update_event(event, %{"location" => "Church"}, :system)
      assert warnings(campaign) == [:changed]

      # Inserted again, the text is up to date
      assert campaign |> insert_block(event) |> warnings() == []
      {:ok, _} = Events.update_event(event, %{"starts_at" => "2031-06-01T09:00:00Z"}, :system)
      assert warnings(campaign) == [:changed]
    end

    test "when the link has changed", %{project: project, campaign: campaign} do
      event = event!(project, %{"external_url" => "https://example.org/a"})
      campaign = insert_block(campaign, event)
      {:ok, _} = Events.update_event(event, %{"external_url" => "https://example.org/b"}, :system)
      assert warnings(campaign) == [:changed]
    end

    test "not when only the newsletter words the date differently", context do
      event = event!(context.project)
      campaign = insert_block(context.campaign, event)
      campaign = %{campaign | text_body: "**Autumn walk**, Sunday at noon"}
      assert warnings(campaign) == []
      {:ok, _} = Events.cancel_event(public_event!(context.project), :system)
      assert warnings(campaign) == []
    end

    test "not for a block that was deleted", %{project: project, campaign: campaign} do
      event = event!(project)
      campaign = insert_block(campaign, event)
      {:ok, _} = Events.update_event(event, %{"location" => "Church"}, :system)
      assert warnings(%{campaign | text_body: "Hello, the walk was in autumn."}) == []
    end

    test "for a block without a button whose event is cancelled", context do
      {event, _} = published_event!(context.project)
      campaign = insert_block(context.campaign, event)
      {:ok, event} = Events.cancel_event(event, :system)
      assert warnings(campaign) == [:cancelled]
      {:ok, _} = Events.archive_event(event, :system)
      assert warnings(campaign) == [:cancelled]
    end

    test "when the newsletter goes out after the start", %{project: project, campaign: campaign} do
      campaign = insert_block(campaign, event!(project))
      assert warnings(campaign, ~U[2031-06-01 09:59:00Z]) == []
      assert warnings(campaign, ~U[2031-06-01 10:00:00Z]) == [:started]
    end

    test "for an all-day event only after its day", %{project: project, campaign: campaign} do
      event =
        event!(project, %{
          "starts_at" => "2031-05-31T22:00:00Z",
          "ends_at" => nil,
          "all_day" => true
        })

      campaign = insert_block(campaign, event)
      assert warnings(campaign, ~U[2031-06-01 21:59:00Z]) == []
      assert warnings(campaign, ~U[2031-06-01 22:00:00Z]) == [:started]
    end

    test "when registration has closed", %{project: project, campaign: campaign} do
      event = public_event!(project, %{"reply_deadline" => "2031-05-01T10:00:00Z"})
      campaign = insert_block(campaign, event)
      assert warnings(campaign, ~U[2031-04-30 10:00:00Z]) == []
      assert warnings(campaign, ~U[2031-05-02 10:00:00Z]) == [:closed]
      {:ok, _} = Events.update_event(event, %{"visibility" => "invited"}, :system)
      assert warnings(campaign) == [:closed]
    end

    test "when the event was deleted", %{project: project, campaign: campaign} do
      event = event!(project)
      campaign = insert_block(campaign, event)
      Keila.Repo.delete!(event)
      assert warnings(campaign) == [:deleted]
    end
  end

  test "a copied campaign keeps the entries", %{project: project, campaign: campaign} do
    event = event!(project)
    campaign = insert_block(campaign, event)
    {:ok, campaign} = Mailings.update_campaign(campaign.id, %{"text_body" => campaign.text_body})
    {:ok, copy} = Mailings.clone_campaign(campaign.id, %{"subject" => "Copy"})
    {:ok, _} = Events.update_event(event, %{"location" => "Church"}, :system)
    assert warnings(copy) == [:changed]
  end

  test "the entries survive the trash", %{project: project, campaign: campaign} do
    event = event!(project)
    insert_block(campaign, event)
    :ok = Keila.Trash.put_campaigns(project.id, [campaign.id])
    Mailings.delete_campaign(campaign.id)
    assert Keila.Repo.aggregate(Keila.Events.CampaignBlock, :count) == 0

    [entry | _] = Keila.Trash.list(project.id).data
    {:ok, _} = Keila.Trash.restore(project.id, entry.id)
    assert [{%{title: "Autumn walk"}, %{}}] = CampaignBlocks.list(campaign)
  end

  describe "the text of a block" do
    @types [:markdown, :block, :mjml, :html, :text]

    defp all_text(event, language \\ nil) do
      button = CampaignBlocks.button(event)

      Enum.map(
        @types,
        &{&1,
         inspect(Content.build(event, button, &1, language),
           limit: :infinity,
           printable_limit: :infinity
         )}
      )
    end

    test "has the title, date, place, meeting point, time zone and button", %{project: project} do
      event = public_event!(project, %{"meeting_point" => "At the bridge"})

      for {type, text} <- all_text(event) do
        for part <- [
              "Autumn walk",
              "Sunday, 01.06.2031, 12:00",
              "Town hall",
              "Meeting point: At the bridge",
              "local time in Luxembourg",
              "Register",
              "/register/#{event.public_key}"
            ] do
          assert text =~ part, "#{type} without #{part}"
        end
      end
    end

    test "never has the online link, the entry code or numbers", %{project: project} do
      event =
        public_event!(project, %{
          "online_meeting_url" => "https://meet.example.org/secret",
          "access_code" => "4711-X",
          "capacity" => "37"
        })

      for {_type, text} <- all_text(event) do
        refute text =~ "meet.example.org"
        refute text =~ "4711-X"
        # the random key in the link may hold these digits
        refute String.replace(to_string(inspect(text)), event.public_key, "") =~ "37"
      end
    end

    test "has no button without a place to lead to", %{project: project} do
      for {_type, text} <- all_text(event!(project)) do
        refute text =~ "href"
        refute text =~ "button"
        refute text =~ "]("
      end
    end

    test "names no time zone for an all-day event", %{project: project} do
      event = event!(project, %{"all_day" => true})
      for {_type, text} <- all_text(event), do: refute(text =~ "local time")
    end

    test "can be in another language than the event", %{project: project} do
      for {_type, text} <- all_text(public_event!(project), "fr") do
        assert text =~ "S’inscrire"
        assert text =~ "imanche"
      end

      for {_type, text} <- all_text(public_event!(project), "xx"), do: assert(text =~ "Register")
    end
  end

  describe "a title with special characters" do
    @title "*Fest* <b>R&B</b> {{ contact.email }} {% raw %} %Name% [x](y) \"1\""

    # What readers get, through the renderers of the campaign
    defp rendered(project, type, field, content) do
      settings = %Keila.Mailings.Campaign.Settings{type: type}

      contact =
        build(:contact, email: "secret@example.org", first_name: "Ada", last_name: "Baker")

      %Mailings.Campaign{
        project_id: project.id,
        project: project,
        subject: "S",
        settings: settings,
        data: %{},
        sender: build(:mailings_sender)
      }
      |> Map.put(field, content)
      |> Mailings.CampaignRenderer.render_preview(contact)
    end

    test "is shown as it is written", %{project: project} do
      event = event!(project, %{"title" => @title, "location" => "- 1. #Hall_a_"})
      button = CampaignBlocks.button(event)

      for {type, field} <- [
            markdown: :text_body,
            block: :json_body,
            mjml: :mjml_body,
            html: :html_body,
            text: :text_body
          ] do
        %{content: content} = Content.build(event, button, type)

        content =
          case type do
            :block -> %{"blocks" => content |> Jason.encode!() |> Jason.decode!()}
            :mjml -> "<mjml><mj-body>#{content}</mj-body></mjml>"
            _ -> content
          end

        output = rendered(project, type, field, content)
        assert output.valid?, "#{type}: #{inspect(output.errors)}"
        body = if type == :text, do: output.text_body, else: output.html_body
        refute body =~ "secret@example.org"

        shown =
          if type == :text, do: body, else: body |> Floki.parse_document!() |> Floki.text(sep: "")

        # The Markdown renderer sets typographic quotation marks
        shown = shown |> String.replace("\u2060", "") |> String.replace(["“", "”"], "\"")
        assert shown =~ @title, "#{type}: #{shown}"
        assert shown =~ "- 1. #Hall_a_", "#{type}: #{shown}"

        # The invisible characters do not hide the title from the check
        CampaignBlocks.record(
          insert!(:mailings_campaign, project_id: project.id).id,
          event,
          button
        )

        campaign = Map.put(%Mailings.Campaign{}, field, content)
        block = struct!(Keila.Events.CampaignBlock, title: @title)
        assert CampaignBlocks.mentioned?(campaign, block), "#{type}"
      end
    end

    test "leaves addresses in a place whole in Markdown", %{project: project} do
      place =
        "*Hall* https://a.example/_x_/~y~#z*1?q=%C3%A9&b=(2), www.b.example/_w_ or a_b_c@example.org."

      event = event!(project, %{"title" => "Party", "location" => place})
      %{content: content} = Content.build(event, CampaignBlocks.button(event), :markdown)
      html = Floki.parse_document!(rendered(project, :markdown, :text_body, content).html_body)

      assert Floki.text(html) =~ place
      links = html |> Floki.find("a") |> Floki.attribute("href")
      assert "https://a.example/_x_/~y~#z*1?q=%C3%A9&b=(2)" in links
      assert "http://www.b.example/_w_" in links
      assert "mailto:a_b_c@example.org" in links
    end
  end
end
