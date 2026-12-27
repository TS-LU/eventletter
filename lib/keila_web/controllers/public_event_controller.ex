defmodule KeilaWeb.PublicEventController do
  @moduledoc """
  Public reply pages for invited participants (ADR 0002).

  `GET /e/:participant_id/:link_version/:hmac` only checks the link, stores
  the participant in a short-lived, event-scoped session entry and redirects
  to `/e/r/:event_id`. Mail scanners that open the link cannot change a reply.
  Replies are `POST` requests with CSRF protection and a rate limit.

  Opening a link counts per participant id from the link, replying counts
  per participant from the session, and all requests together count against
  a global limit. Sessions, headers and limits are shared with polls, see
  `KeilaWeb.PublicLinks`.
  """
  use KeilaWeb, :controller

  alias Keila.Events
  alias Keila.Events.{Emails, Registrations}
  alias KeilaWeb.PublicLinks

  plug :put_privacy_headers

  plug :rate_limit
       when action in [:link, :reply, :withdraw, :post_withdraw, :withdraw_own, :forget_health]

  @spec link(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def link(conn, %{"participant_id" => id, "link_version" => version, "hmac" => hmac}) do
    with {:ok, participant} <- Events.verify_reply_link(id, version, hmac),
         true <- PublicLinks.active?(participant) do
      conn
      |> PublicLinks.put_link_session(session_key(participant.event_id), participant)
      |> redirect(to: Routes.public_event_path(conn, :show, participant.event_id))
    else
      _ -> render_invalid(conn)
    end
  end

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{"event_id" => event_id}) do
    with {:ok, participant} <- session_participant(conn, event_id),
         %{} = event <- Events.get_event(participant.event_id) do
      render_show(conn, event, participant, nil)
    else
      _ -> render_invalid(conn)
    end
  end

  @spec reply(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def reply(conn, %{"event_id" => event_id, "reply" => action} = params)
      when action in ["accept", "decline", "maybe"] do
    with {:ok, participant} <- session_participant(conn, event_id) do
      # The form must have been rendered for the person of this session.
      with {:ok, _} <- PublicLinks.verify_form_token(params["form"], participant),
           {:ok, participant} <-
             Events.reply(
               participant,
               String.to_existing_atom(action),
               [actor: :participant] ++ guests(params) ++ answers(params)
             ) do
        event = Events.get_event(participant.event_id)
        put_event_locale(event)

        conn
        |> put_flash(:info, saved_message(participant))
        |> render_show(event, participant, nil)
      else
        {:error, :other_person} ->
          event = Events.get_event(participant.event_id)

          conn
          |> put_status(409)
          |> render_show(event, participant, :other_person)

        {:error, reason} ->
          event = Events.get_event(participant.event_id)

          conn
          |> put_status(422)
          |> render_show(event, participant, reason)
      end
    else
      _ -> render_invalid(conn)
    end
  end

  def reply(conn, _params), do: render_invalid(conn)

  # Withdrawing the consent for special categories of data (ADR 0032). The link
  # of an email only shows the page; the button on it changes anything, so mail
  # scanners that open links withdraw nobody.
  @spec withdraw(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def withdraw(conn, %{"participant_id" => id, "link_version" => version, "hmac" => hmac}) do
    with {:ok, participant} <- Events.verify_withdraw_link(id, version, hmac),
         %{} = event <- Events.get_event(participant.event_id) do
      put_event_locale(event)
      render(conn, "withdraw.html", event: event, action: withdraw_path(participant), done: false)
    else
      _ -> render_invalid(conn)
    end
  end

  @spec post_withdraw(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_withdraw(conn, %{"participant_id" => id, "link_version" => version, "hmac" => hmac}) do
    with {:ok, participant} <- Events.verify_withdraw_link(id, version, hmac),
         %{} = event <- Events.get_event(participant.event_id) do
      Registrations.withdraw(participant)
      put_event_locale(event)
      render(conn, "withdraw.html", event: event, action: nil, done: true)
    else
      _ -> render_invalid(conn)
    end
  end

  @spec withdraw_own(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def withdraw_own(conn, %{"event_id" => event_id} = params) do
    with {:ok, participant} <- session_participant(conn, event_id),
         {:ok, _} <- PublicLinks.verify_form_token(params["form"], participant),
         %{} = event <- Events.get_event(participant.event_id) do
      Registrations.withdraw(participant)
      put_event_locale(event)
      render(conn, "withdraw.html", event: event, action: nil, done: true)
    else
      _ -> render_invalid(conn)
    end
  end

  # Erases the answers about health, which withdraws the consent to them. The
  # reply stays, and it works after the deadlines (ADR 0044).
  @spec forget_health(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def forget_health(conn, %{"event_id" => event_id} = params) do
    with {:ok, participant} <- session_participant(conn, event_id),
         {:ok, _} <- PublicLinks.verify_form_token(params["form"], participant),
         %{} = event <- Events.get_event(participant.event_id) do
      Keila.Events.Answers.forget_health(event, participant)
      put_event_locale(event)

      conn
      |> put_flash(:info, dgettext("events", "The health information has been deleted."))
      |> render_show(event, Events.get_participant(participant.id), nil)
    else
      _ -> render_invalid(conn)
    end
  end

  # The notice about answers and guest names, also for guests, who have no
  # personal link.
  @spec notice(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def notice(conn, %{"event_id" => segment}) do
    with id when not is_nil(id) <- Keila.PublicAddress.resolve(Keila.Events.Event, segment),
         %{} = event <- Events.get_event(id),
         true <- event.state != :draft and Keila.Events.Answers.asked?(event) do
      put_event_locale(event)

      render(conn, "notice.html",
        event: event,
        privacy: Keila.ProjectSettings.get_or_new(event.project_id)
      )
    else
      _ -> render_invalid(conn)
    end
  end

  defp withdraw_path(participant) do
    Routes.public_event_path(
      KeilaWeb.Endpoint,
      :post_withdraw,
      participant.id,
      participant.link_version,
      Keila.PersonalLinks.hmac("event-withdraw", participant.id, participant.link_version)
    )
  end

  # The form sends the marker whenever it showed questions, so that emptied
  # fields erase what was there.
  defp answers(%{"reply" => reply} = params) when reply != "decline" do
    if params["asked"],
      do: [answers: Map.take(params, ["answers", "consents", "seen", "guest_names"])],
      else: []
  end

  defp answers(_params), do: []

  defp guests(%{"guests" => guests}) when is_binary(guests) do
    case Integer.parse(guests) do
      {count, ""} -> [guests: count]
      _ -> []
    end
  end

  defp guests(_params), do: []

  defp saved_message(%{state: :waitlisted}),
    do: dgettext("events", "You are on the waiting list.")

  defp saved_message(_participant), do: dgettext("events", "Your reply has been saved.")

  @spec ics(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def ics(conn, %{"event_id" => event_id}) do
    with {:ok, participant} <- session_participant(conn, event_id),
         true <- participant.state != :cancelled_by_organiser,
         %{} = event <- Events.get_event(participant.event_id) do
      conn
      |> put_resp_content_type("text/calendar")
      |> put_resp_header("content-disposition", ~s(attachment; filename="event.ics"))
      |> send_resp(200, Keila.Events.Ics.build_for(event, participant))
    else
      _ -> render_invalid(conn)
    end
  end

  @spec attachment(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def attachment(conn, %{"event_id" => event_id, "id" => id}) do
    with {:ok, participant} <- session_participant(conn, event_id),
         true <- participant.state != :cancelled_by_organiser,
         %{} = event <- Events.get_event(participant.event_id),
         # Same rule as the link on the page: no files of a cancelled event.
         true <- event.state != :cancelled,
         %{} = attachment <- Events.get_event_attachment(event, id) do
      KeilaWeb.PrivateFile.send_download(conn, attachment)
    else
      _ -> render_invalid(conn)
    end
  end

  defp render_show(conn, event, participant, error) do
    put_event_locale(event)

    render(conn, "show.html",
      event: event,
      participant: participant,
      attachments: Events.get_event_attachments(event),
      reply_blocker: Events.reply_blocker(event, participant),
      form_token: PublicLinks.form_token(participant),
      error: error
    )
  end

  defp put_event_locale(event) do
    Gettext.put_locale(KeilaWeb.Gettext.Backend, Emails.locale(event))
  end

  defp session_participant(conn, event_id) do
    with {:ok, participant} <-
           PublicLinks.link_session_participant(
             conn,
             session_key(event_id),
             &Events.get_participant/1
           ),
         true <- to_string(participant.event_id) == to_string(event_id) do
      {:ok, participant}
    else
      _ -> :error
    end
  end

  defp session_key(event_id), do: "event_reply:" <> to_string(event_id)

  defp render_invalid(conn) do
    conn
    |> put_status(404)
    |> render("invalid.html")
  end

  defp put_privacy_headers(conn, opts), do: PublicLinks.put_privacy_headers(conn, opts)

  defp rate_limit(conn, _opts) do
    if PublicLinks.within_limits?(participant_bucket(conn)) do
      conn
    else
      conn
      |> put_status(429)
      |> render("rate_limited.html")
      |> halt()
    end
  end

  defp participant_bucket(%{params: %{"participant_id" => id}} = conn)
       when is_binary(id) and byte_size(id) <= 64 do
    if action_name(conn) in [:link, :withdraw, :post_withdraw], do: "event-link:" <> id
  end

  defp participant_bucket(%{params: %{"event_id" => event_id}} = conn) do
    case get_session(conn, session_key(event_id)) do
      %{"participant_id" => id} -> "event-reply:" <> to_string(id)
      _ -> nil
    end
  end

  defp participant_bucket(_conn), do: nil

  @doc false
  def global_rate_limit_bucket, do: PublicLinks.global_bucket()
end
