defmodule Keila.Polls.CampaignBlocksTest do
  use Keila.DataCase, async: true

  alias Keila.{Mailings, Polls}
  alias Keila.Polls.CampaignBlocks
  alias KeilaWeb.CampaignPollBlocks.Content

  @types [:markdown, :block, :mjml, :html, :text]
  @closes_at ~U[2031-05-20 16:00:00Z]

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    campaign = insert!(:mailings_campaign, project_id: project.id)
    %{user: user, project: project, campaign: campaign}
  end

  defp poll!(project, attrs \\ %{}) do
    params = %{
      "title" => "Summer party",
      "location" => "Town hall",
      "time_zone" => "Europe/Luxembourg",
      "language" => "en",
      "closes_at" => @closes_at,
      "online_meeting_url" => "https://meet.example.org/secret",
      "options" => [
        %{"starts_at" => "2031-06-01T10:00:00Z", "ends_at" => "2031-06-01T12:00:00Z"},
        %{"starts_at" => "2031-06-07T22:00:00Z", "all_day" => true}
      ]
    }

    {:ok, poll} = Polls.create_poll(project.id, Map.merge(params, attrs))
    Polls.get_poll(poll.id)
  end

  defp open!(poll) do
    {:ok, _} = Polls.open_poll(poll)
    Polls.get_poll(poll.id)
  end

  defp insert_block(campaign, poll) do
    CampaignBlocks.record(campaign.id, poll)
    %{content: text} = Content.build(poll, CampaignBlocks.target(poll), :markdown)
    %{campaign | text_body: "Hello\n\n" <> text}
  end

  # The reasons that apply when the campaign is sent at `at`
  defp warnings(campaign, at \\ DateTime.utc_now()) do
    for {block, poll} <- CampaignBlocks.list(campaign),
        CampaignBlocks.mentioned?(campaign, block),
        {reason, from} <- CampaignBlocks.reasons(block, poll),
        is_nil(from) or DateTime.compare(from, at) != :gt,
        do: reason
  end

  defp text(poll, type, language \\ nil, target \\ :invited) do
    poll
    |> Content.build(target, type, language)
    |> inspect(limit: :infinity, printable_limit: :infinity)
  end

  test "lists running polls before drafts and leaves out what is over", context do
    %{project: project, user: user} = context
    poll!(project, %{"title" => "Draft"})
    project |> poll!(%{"title" => "Running", "closes_at" => ~U[2031-07-01 10:00:00Z]}) |> open!()
    project |> poll!(%{"title" => "Running, no end", "closes_at" => nil}) |> open!()

    {:ok, _} = project |> poll!(%{"title" => "Closed"}) |> open!() |> Polls.close_poll()

    project
    |> poll!(%{"title" => "Past its closing time"})
    |> Ecto.Changeset.change(closes_at: ~U[2020-01-01 10:00:00Z])
    |> Keila.Repo.update!()

    {:ok, other} = Keila.Projects.create_project(user.id, params(:project))
    poll!(other, %{"title" => "Of somebody else"})

    {polls, more?} = CampaignBlocks.insertable(project.id)
    assert Enum.map(polls, & &1.title) == ["Running", "Running, no end", "Draft"]
    refute more?
  end

  test "lists at most 50", %{project: project} do
    for i <- 1..51, do: poll!(project, %{"title" => "Poll #{i}"})
    assert {polls, true} = CampaignBlocks.insertable(project.id)
    assert length(polls) == 50
  end

  describe "the text of a block" do
    test "has the question, place, dates, time zone, closing time and how to answer", context do
      poll = context.project |> poll!() |> open!()

      for type <- @types do
        text = text(poll, type)

        for part <- [
              "Summer party",
              "Town hall",
              "Proposed dates:",
              "Sunday, 01.06.2031, 12:00",
              "Sunday, 08.06.2031",
              "Answers until Tuesday, 20.05.2031, 18:00",
              "Luxembourg",
              "Invited people answer through the personal link in their invitation email."
            ] do
          assert text =~ part, "#{type} is missing #{part}: #{text}"
        end

        refute text =~ "meet.example.org", "#{type}"
        refute text =~ "http", "#{type}"
        refute text =~ "/p/", "#{type}"
      end
    end

    test "lists the options of a choice and the shifts of a helper list", context do
      choice =
        poll!(context.project, %{
          "kind" => "choice",
          "closes_at" => nil,
          "options" => [%{"label" => "Pizza"}, %{"label" => "Salad"}]
        })

      %{content: text} = Content.build(choice, :invited, :text)
      assert text =~ "To choose from:\n• Pizza\n• Salad"
      refute text =~ "Answers until"

      helpers =
        poll!(context.project, %{
          "kind" => "helpers",
          "options" => [
            %{"label" => "Cake stall", "starts_at" => "2031-06-01T10:00:00Z", "capacity" => "3"}
          ]
        })

      %{content: text} = Content.build(helpers, :invited, :text)
      assert text =~ "Tasks and shifts:\n• Cake stall (Sunday, 01.06.2031, 12:00)"
      # The number of places is not named, as it says nothing about the free ones
      refute text =~ "place"
    end

    test "does not list the answers of a vote", %{project: project} do
      text = text(poll!(project, %{"kind" => "vote", "options" => []}), :text)

      assert text =~ "Summer party"
      refute text =~ "Abstain"
      refute text =~ "•"
    end

    test "says nothing about who answered what", %{project: project} do
      for anonymous <- ["true", "false"] do
        poll = poll!(project, %{"anonymous" => anonymous})
        contacts = insert_n!(:contact, 3, fn _ -> [project_id: project.id] end)
        {:ok, 3} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
        poll = open!(poll)
        before = Enum.map(@types, &Content.build(poll, :invited, &1))

        for participant <- Polls.get_poll_participants(poll) do
          answers = Map.new(poll.options, &{to_string(&1.id), "yes"})
          {:ok, _} = Polls.answer_all(participant, answers)
        end

        poll = Polls.get_poll(poll.id)
        assert Enum.map(@types, &Content.build(poll, :invited, &1)) == before
      end
    end

    test "is in the language of the poll unless another one is chosen", %{project: project} do
      poll = poll!(project, %{"language" => "de"})
      assert text(poll, :text) =~ "Terminvorschläge:"
      assert text(poll, :text) =~ "Eingeladene antworten über den persönlichen Link"
      assert text(poll, :text, "fr") =~ "Dates proposées :"
      assert text(poll, :text, "nonsense") =~ "Terminvorschläge:"
    end

    test "gets a button for a page that everybody may open", %{project: project} do
      poll = poll!(project)
      url = "https://example.org/o/p/(key)"

      for type <- @types do
        text = text(poll, type, nil, {:open, url})
        assert text =~ "https://example.org/o/p/%28key%29", "#{type}: #{text}"
        assert text =~ "Answer", "#{type}"
        refute text =~ "Invited people", "#{type}"
      end
    end
  end

  describe "target/1" do
    test "is the public page of an open poll, personal links otherwise", %{project: project} do
      assert CampaignBlocks.target(poll!(project)) == :invited

      Keila.OpenPollsTestHelper.open_polls_ready!(project)
      poll = Keila.OpenPollsTestHelper.open_poll!(project)
      %{public_key: key} = Keila.Polls.Open.settings(poll)

      assert {:open, url} = CampaignBlocks.target(poll)
      assert String.ends_with?(url, "/o/p/" <> key)

      %{content: text} = Content.build(poll, CampaignBlocks.target(poll), :text)
      assert text =~ "/o/p/"
      refute text =~ "Invited people"
    end

    test "a renewed link makes the inserted block outdated", %{project: project} do
      Keila.OpenPollsTestHelper.open_polls_ready!(project)
      poll = Keila.OpenPollsTestHelper.open_poll!(project)
      campaign = insert!(:mailings_campaign, project_id: project.id)
      block = CampaignBlocks.record(campaign.id, poll)
      refute {:changed, nil} in CampaignBlocks.reasons(block, poll)

      {:ok, _} = Keila.Polls.Open.renew_public_key(poll)
      assert {:changed, nil} in CampaignBlocks.reasons(block, poll)
    end
  end

  describe "texts with special characters" do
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

    test "are shown as they are written", %{project: project} do
      poll =
        poll!(project, %{
          "title" => @title,
          "kind" => "choice",
          "options" => [%{"label" => "- 1. #Hall_a_ {{ contact.email }}"}]
        })

      for {type, field} <- [
            markdown: :text_body,
            block: :json_body,
            mjml: :mjml_body,
            html: :html_body,
            text: :text_body
          ] do
        %{content: content} = Content.build(poll, :invited, type)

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
        assert shown =~ "- 1. #Hall_a_ {{ contact.email }}", "#{type}: #{shown}"

        # The invisible characters do not hide the title from the check
        block = struct!(Keila.Polls.CampaignBlock, title: @title)
        campaign = Map.put(%Mailings.Campaign{}, field, content)
        assert CampaignBlocks.mentioned?(campaign, block), "#{type}"
      end
    end
  end

  describe "the notes" do
    test "none for a running poll that has not changed", %{project: project, campaign: campaign} do
      poll = project |> poll!() |> open!()
      campaign = insert_block(campaign, poll)
      assert warnings(campaign) == []

      # Answers and another order of the options change nothing in the block
      contact = insert!(:contact, project_id: project.id)
      {:ok, 1} = Polls.add_participants(poll, [contact.id])
      [participant] = Polls.get_poll_participants(poll)
      [first, second] = poll.options
      {:ok, _} = Polls.answer_all(participant, %{to_string(first.id) => "yes"})

      for {option, position} <- [{first, 1}, {second, 0}] do
        option |> Ecto.Changeset.change(position: position) |> Keila.Repo.update!()
      end

      assert warnings(campaign) == []
    end

    test "say that a draft is not running", %{project: project, campaign: campaign} do
      campaign = insert_block(campaign, poll!(project))
      assert warnings(campaign) == [:draft]
    end

    test "name changes to the question, place, dates or closing time", context do
      %{project: project, campaign: campaign} = context

      for change <- [
            [title: "Winter party"],
            [location: "Church"],
            [closes_at: ~U[2031-05-21 16:00:00Z]]
          ] do
        poll = project |> poll!() |> open!()
        campaign = insert_block(campaign, poll)
        poll |> Ecto.Changeset.change(change) |> Keila.Repo.update!()
        assert warnings(campaign) == [:changed], inspect(change)
        Keila.Repo.delete_all(Keila.Polls.CampaignBlock)
      end

      poll = project |> poll!() |> open!()
      campaign = insert_block(campaign, poll)
      [first | _] = poll.options

      first
      |> Ecto.Changeset.change(starts_at: ~U[2031-06-02 10:00:00Z])
      |> Keila.Repo.update!()

      assert warnings(campaign) == [:changed]
    end

    test "apply from the closing time on", %{project: project, campaign: campaign} do
      poll = project |> poll!() |> open!()
      campaign = insert_block(campaign, poll)
      assert warnings(campaign, DateTime.add(@closes_at, -60)) == []
      assert warnings(campaign, @closes_at) == [:closed]
    end

    test "say that a poll is closed or gone", %{project: project, campaign: campaign} do
      poll = project |> poll!() |> open!()
      campaign = insert_block(campaign, poll)
      {:ok, _} = Polls.close_poll(poll)
      assert warnings(campaign) == [:closed]

      Keila.Repo.delete!(Polls.get_poll(poll.id))
      assert warnings(campaign) == [:deleted]
    end

    test "are not there for a block that was deleted", %{project: project, campaign: campaign} do
      campaign = insert_block(campaign, poll!(project))
      assert warnings(%{campaign | text_body: "Hello"}) == []
    end
  end

  test "a copied campaign keeps the entries", %{project: project, campaign: campaign} do
    campaign = insert_block(campaign, poll!(project))
    {:ok, campaign} = Mailings.update_campaign(campaign.id, %{"text_body" => campaign.text_body})
    {:ok, copy} = Mailings.clone_campaign(campaign.id, %{"subject" => "Copy"})
    assert warnings(copy) == [:draft]
  end

  test "the entries survive the trash", %{project: project, campaign: campaign} do
    insert_block(campaign, poll!(project))
    :ok = Keila.Trash.put_campaigns(project.id, [campaign.id])
    Mailings.delete_campaign(campaign.id)
    assert Keila.Repo.aggregate(Keila.Polls.CampaignBlock, :count) == 0

    [entry | _] = Keila.Trash.list(project.id).data
    {:ok, _} = Keila.Trash.restore(project.id, entry.id)
    assert [{%{title: "Summer party"}, %{}}] = CampaignBlocks.list(campaign)
  end
end
