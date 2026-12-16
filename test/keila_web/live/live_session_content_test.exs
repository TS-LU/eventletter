defmodule KeilaWeb.LiveSessionContentTest do
  @moduledoc """
  The session of a live page is signed, but not encrypted, and is part of the
  page. It must not carry secrets.
  """

  use KeilaWeb.ConnCase

  alias Keila.ContentTemplates

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    base = "/projects/#{project.id}"

    shared =
      insert!(:mailings_shared_sender,
        config: %{type: "ses", ses_access_key: "key", ses_secret: "SharedSecretProbe"}
      )

    sender =
      insert!(:mailings_sender,
        project_id: project.id,
        config: %{type: "smtp", smtp_password: "SmtpPasswordProbe"}
      )

    insert!(:mailings_sender, project_id: project.id, shared_sender_id: shared.id)

    campaign = insert!(:mailings_campaign, project_id: project.id, sender_id: sender.id)

    sent =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        sent_at: ~U[2026-01-01 10:00:00Z]
      )

    {:ok, content_template} =
      ContentTemplates.create_template_from_campaign(campaign, "Template")

    pages = [
      "#{base}/senders/new",
      "#{base}/senders/#{sender.id}/edit",
      "#{base}/content-templates/#{content_template.id}",
      "#{base}/campaigns/#{campaign.id}",
      "#{base}/campaigns/#{sent.id}/stats"
    ]

    {:ok, conn: conn, user: user, pages: pages}
  end

  test "no live page carries secrets in its session", %{conn: conn, user: user, pages: pages} do
    secrets = ["SmtpPasswordProbe", "SharedSecretProbe", user.password_hash]

    for page <- pages do
      sessions = live_sessions(html_response(get(conn, page), 200))
      assert sessions != [], "#{page} has no live view"

      for session <- sessions, secret <- secrets do
        refute session =~ secret, "#{page} carries a secret in its session"
      end
    end
  end

  # The signed payload of every live view of a page, as readable as it is for
  # whoever has the page.
  defp live_sessions(html) do
    for [_, token] <- Regex.scan(~r/data-phx-session="([^"]+)"/, html) do
      [_, payload, _] = String.split(token, ".")
      Base.url_decode64!(payload, padding: false)
    end
  end
end
