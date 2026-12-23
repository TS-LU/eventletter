defmodule KeilaWeb.CampaignSendReviewLiveTest do
  use KeilaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  alias Keila.{Contacts, Mailings, Repo}
  alias Keila.Mailings.Message

  @endpoint KeilaWeb.Endpoint

  # 12 contacts in the group, one unsubscribed, one unreachable
  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    sender =
      insert!(:mailings_sender,
        project_id: project.id,
        from_email: "board@example.org",
        config: %{type: "test"}
      )

    {:ok, segment} =
      Contacts.create_segment(project.id, %{
        "name" => "Board",
        "filter" => %{"data.group" => "board"}
      })

    contacts = for i <- 1..10, do: board_contact(project, "c#{i}@example.org")
    board_contact(project, "gone@example.org", status: :unsubscribed)
    board_contact(project, "bounced@example.org", status: :unreachable)
    insert!(:contact, project_id: project.id, email: "other@example.org")

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        segment_id: segment.id,
        subject: "Invitation",
        text_body: "Hello",
        settings: %{type: :markdown}
      )

    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, _html} = live(conn)

    %{
      lv: lv,
      project: project,
      sender: sender,
      segment: segment,
      campaign: campaign,
      contacts: contacts
    }
  end

  defp board_contact(project, email, attrs \\ []) do
    insert!(
      :contact,
      [project_id: project.id, email: email, data: %{"group" => "board"}] ++ attrs
    )
  end

  defp unsubscribe(contact),
    do: contact |> Ecto.Changeset.change(status: :unsubscribed) |> Repo.update!()

  defp sent?(campaign), do: not is_nil(Mailings.get_campaign(campaign.id).sent_at)

  # Delivery runs in a task of its own
  defp wait_until_sent(campaign, attempts \\ 100) do
    cond do
      sent?(campaign) -> :ok
      attempts == 0 -> flunk("the campaign was not sent")
      true -> Process.sleep(20) && wait_until_sent(campaign, attempts - 1)
    end
  end

  defp row(html, name),
    do:
      html
      |> Floki.parse_document!()
      |> Floki.find(~s([data-test="review-send"] [data-row="#{name}"]))

  defp row_text(html, name),
    do: html |> row(name) |> Floki.text(sep: " ") |> String.replace(~r/\s+/, " ")

  defp changed?(html, name), do: Floki.attribute(row(html, name), "data-changed") != []

  defp disabled?(lv, button), do: has_element?(lv, "#{button}[disabled]")

  test "shows sender, recipients, subject and who is left out", %{lv: lv} do
    html = render_click(lv, "review")

    assert row_text(html, "sender") =~ "board@example.org"
    assert row_text(html, "recipients") =~ "10 people"
    assert row_text(html, "recipients") =~ "Group: Board"

    assert row_text(html, "recipients") =~
             "Not included: 1 unsubscribed contact · 1 unreachable contact"

    assert row_text(html, "subject") =~ "Invitation"
    assert row_text(html, "attachments") =~ "None"
    assert has_element?(lv, "#confirm-send", "Send to 10 people")
    refute disabled?(lv, "#confirm-send")
  end

  test "the confirmed overview is sent", %{lv: lv, campaign: campaign} do
    render_click(lv, "review")
    render_click(lv, "send")

    assert_push_event(lv, "campaign-sending", %{})
    wait_until_sent(campaign)
    assert Repo.aggregate(Message, :count) == 10
  end

  test "nothing is sent when a recipient left after the overview was opened", context do
    %{lv: lv, campaign: campaign, contacts: [first | _]} = context
    render_click(lv, "review")
    unsubscribe(first)

    html = render_click(lv, "send")

    refute sent?(campaign)
    assert Repo.aggregate(Message, :count) == 0
    assert html =~ "Something has changed since you opened this."
    assert changed?(html, "recipients")
    refute changed?(html, "subject")
    assert has_element?(lv, "#confirm-send", "Send to 9 people")

    # What is shown now can be confirmed
    render_click(lv, "send")
    wait_until_sent(campaign)
    assert Repo.aggregate(Message, :count) == 9
  end

  test "the same number of other people counts as a change", context do
    %{lv: lv, project: project, campaign: campaign, contacts: [first | _]} = context
    render_click(lv, "review")
    unsubscribe(first)
    board_contact(project, "new@example.org")

    html = render_click(lv, "send")

    refute sent?(campaign)
    assert changed?(html, "recipients")
    assert has_element?(lv, "#confirm-send", "Send to 10 people")
  end

  test "a subject saved elsewhere is shown before it is sent", context do
    %{lv: lv, campaign: campaign} = context
    render_click(lv, "review")
    {:ok, _} = Mailings.update_campaign(campaign.id, %{"subject" => "New date"})

    html = render_click(lv, "send")

    refute sent?(campaign)
    assert changed?(html, "subject")
    assert row_text(html, "subject") =~ "New date"
  end

  test "text and sender changed elsewhere are marked", context do
    %{lv: lv, campaign: campaign, sender: sender} = context
    render_click(lv, "review")
    {:ok, _} = Mailings.update_campaign(campaign.id, %{"text_body" => "Another text"})
    sender |> Ecto.Changeset.change(from_email: "new@example.org") |> Repo.update!()

    html = render_click(lv, "send")

    refute sent?(campaign)
    assert changed?(html, "content")
    assert changed?(html, "sender")
  end

  test "sending without an open overview only shows it", %{lv: lv, campaign: campaign} do
    html = render_click(lv, "send")

    refute sent?(campaign)
    assert row_text(html, "recipients") =~ "10 people"
  end

  test "a deleted contact group blocks sending", context do
    %{lv: lv, campaign: campaign, segment: segment} = context
    render_click(lv, "review")
    Repo.delete!(segment)

    html = render_click(lv, "send")

    refute sent?(campaign)
    assert html =~ "The chosen contact group was deleted."
    assert html =~ "Choose another contact group first."
    refute html =~ "All contacts"
    assert disabled?(lv, "#confirm-send")

    render_click(lv, "send")
    refute sent?(campaign)
    assert Repo.aggregate(Message, :count) == 0
  end

  test "nobody to send to blocks sending", %{lv: lv, contacts: contacts} do
    Enum.each(contacts, &unsubscribe/1)

    html = render_click(lv, "review")

    assert row_text(html, "recipients") =~ "0 people"
    assert html =~ "Nobody would receive this campaign."
    assert disabled?(lv, "#confirm-send")
  end

  test "schedules only what was confirmed", context do
    %{lv: lv, campaign: campaign, contacts: [first | _]} = context
    schedule = %{"date" => "2099-06-01", "time" => "18:00", "timezone" => "Europe/Luxembourg"}
    render_click(lv, "review")
    unsubscribe(first)

    render_submit(lv, "schedule", %{"schedule" => schedule})
    assert is_nil(Mailings.get_campaign(campaign.id).scheduled_for)

    render_submit(lv, "schedule", %{"schedule" => schedule})
    assert Mailings.get_campaign(campaign.id).scheduled_for == ~U[2099-06-01 16:00:00Z]
  end

  test "a time that the clock change makes ambiguous is refused", context do
    %{lv: lv, campaign: campaign} = context
    render_click(lv, "review")

    render_submit(lv, "schedule", %{
      "schedule" => %{
        "date" => "2099-10-25",
        "time" => "02:30",
        "timezone" => "Europe/Luxembourg"
      }
    })

    assert_push_event(lv, "close-send-dialogs", %{})
    assert is_nil(Mailings.get_campaign(campaign.id).scheduled_for)
  end
end
