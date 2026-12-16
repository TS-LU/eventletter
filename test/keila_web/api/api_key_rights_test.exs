defmodule KeilaWeb.ApiKeyRightsTest do
  use KeilaWeb.ApiCase

  alias Keila.Auth.ApiKeyRights

  setup %{project: project} do
    campaign = insert!(:mailings_campaign, project_id: project.id)
    %{campaign: campaign}
  end

  defp key(context, rights) do
    {:ok, token} = Auth.create_api_key(context.user.id, context.project.id, "key", rights)
    put_token_header(build_conn(), token.key)
  end

  defp sends(conn, campaign) do
    [
      post_json(conn, "/api/v1/campaigns/#{campaign.id}/actions/send", %{}),
      post_json(conn, "/api/v1/campaigns/#{campaign.id}/actions/schedule", %{
        "data" => %{"scheduled_for" => "2099-01-01T10:00:00Z"}
      }),
      post_json(conn, "/api/v1/messages", %{"data" => %{"recipient_email" => "a@example.org"}})
    ]
  end

  defp create_contact(conn),
    do: post_json(conn, "/api/v1/contacts", %{"data" => %{"email" => "new@example.org"}})

  defp missing(conn), do: json_response(conn, 403)["errors"] |> hd() |> Map.fetch!("title")

  test "a new key only reads", context do
    conn = key(context, [])

    assert json_response(get(conn, "/api/v1/campaigns"), 200)
    assert missing(create_contact(conn)) =~ ~s("write")
    assert missing(delete(conn, "/api/v1/campaigns/#{context.campaign.id}")) =~ ~s("write")

    for refused <- sends(conn, context.campaign), do: assert(missing(refused) =~ ~s("send"))
  end

  test "a key that may write does not send", context do
    conn = key(context, ["write"])

    assert json_response(create_contact(conn), 200)
    for refused <- sends(conn, context.campaign), do: assert(missing(refused) =~ ~s("send"))
  end

  test "a key that may write does not submit a form, which sends email", context do
    form = insert!(:contacts_form, project_id: context.project.id)
    conn = key(context, ["write"])
    conn = post_json(conn, "/api/v1/forms/#{form.id}/actions/submit", %{"data" => %{}})

    assert missing(conn) =~ ~s("send")
  end

  test "changing a scheduled campaign needs send", context do
    path = "/api/v1/campaigns/#{context.campaign.id}"
    change = %{"data" => %{"subject" => "Changed"}}

    assert json_response(patch_json(key(context, ["write"]), path, change), 200)

    Keila.Repo.update!(
      Ecto.Changeset.change(context.campaign, scheduled_for: ~U[2099-01-01 10:00:00Z])
    )

    assert missing(patch_json(key(context, ["write"]), path, change)) =~ ~s("send")
    assert json_response(patch_json(key(context, ["send", "write"]), path, change), 200)
  end

  test "changing or deleting what a scheduled campaign uses needs send", context do
    segment = insert!(:contacts_segment, project_id: context.project.id)

    {:ok, template} =
      Keila.Templates.create_template(context.project.id, %{"name" => "L", "type" => "text"})

    Keila.Repo.update!(
      Ecto.Changeset.change(context.campaign,
        segment_id: segment.id,
        template_id: template.id,
        scheduled_for: ~U[2099-01-01 10:00:00Z]
      )
    )

    conn = key(context, ["write"])

    for path <- ["/api/v1/segments/#{segment.id}", "/api/v1/templates/#{template.id}"] do
      assert missing(patch_json(conn, path, %{"data" => %{"name" => "Changed"}})) =~ ~s("send")
      assert missing(delete(conn, path)) =~ ~s("send")
    end
  end

  test "changing a campaign whose emails are still being written needs send", context do
    insert!(:message,
      project_id: context.project.id,
      campaign_id: context.campaign.id,
      status: :unrendered
    )

    conn = key(context, ["write"])
    path = "/api/v1/campaigns/#{context.campaign.id}"

    assert missing(patch_json(conn, path, %{"data" => %{"subject" => "Changed"}})) =~ ~s("send")
  end

  test "rendering a message sends nothing and needs only read", context do
    conn = post_json(key(context, []), "/api/v1/messages/actions/render", %{"data" => %{}})

    refute conn.status == 403
  end

  test "changing an event with a waiting list needs send", context do
    {event, [participant]} = Keila.EventsTestHelper.published_event!(context.project)
    path = "/api/v1/events/#{event.id}"
    change = %{"data" => %{"title" => "Changed"}}

    assert patch_json(key(context, ["write"]), path, change).status == 200

    Keila.Repo.update!(Ecto.Changeset.change(participant, state: :waitlisted))

    assert missing(patch_json(key(context, ["write"]), path, change)) =~ ~s("send")
  end

  test "a key that may send does so", context do
    conn = key(context, ["send"])
    conn = post_json(conn, "/api/v1/campaigns/#{context.campaign.id}/actions/send", %{})

    assert json_response(conn, 202)
  end

  test "a key from before keeps every right", %{authorized_conn: conn, campaign: campaign} do
    assert json_response(create_contact(conn), 200)

    assert json_response(
             post_json(conn, "/api/v1/campaigns/#{campaign.id}/actions/send", %{}),
             202
           )
  end

  test "a new key expires after 90 days", context do
    {:ok, token} = Auth.create_api_key(context.user.id, context.project.id)

    assert ApiKeyRights.of(token) == ["read"]
    assert DateTime.diff(token.expires_at, DateTime.utc_now(), :day) in 89..90
  end

  test "an expired key is refused", context do
    {:ok, token} = Auth.create_api_key(context.user.id, context.project.id)
    Keila.Repo.update!(Ecto.Changeset.change(token, expires_at: ~U[2000-01-01 00:00:00Z]))

    assert json_response(get(put_token_header(build_conn(), token.key), "/api/v1/campaigns"), 403)
  end
end
