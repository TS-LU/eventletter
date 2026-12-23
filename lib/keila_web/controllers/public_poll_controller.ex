defmodule KeilaWeb.PublicPollController do
  @moduledoc """
  Public answer pages of date polls (ADR 0007).

  Works like the reply pages of events: `GET /p/:participant_id/:link_version/:hmac`
  only checks the link, stores the participant in a short-lived, poll-scoped
  session entry and redirects to `/p/r/:poll_id`. Mail scanners that open the
  link cannot answer. Answers are `POST` requests with CSRF protection and
  the rate limits of `KeilaWeb.PublicLinks`.
  """
  use KeilaWeb, :controller

  alias Keila.Polls
  alias KeilaWeb.PublicLinks

  plug :put_privacy_headers
  plug :rate_limit when action in [:link, :answer]

  @spec link(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def link(conn, %{"participant_id" => id, "link_version" => version, "hmac" => hmac}) do
    with {:ok, participant} <- Polls.verify_answer_link(id, version, hmac),
         true <- PublicLinks.active?(participant) do
      conn
      |> PublicLinks.put_link_session(session_key(participant.poll_id), participant)
      |> redirect(to: Routes.public_poll_path(conn, :show, participant.poll_id))
    else
      _ -> render_invalid(conn)
    end
  end

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{"poll_id" => poll_id}) do
    with {:ok, participant} <- session_participant(conn, poll_id),
         %{} = poll <- Polls.get_poll(participant.poll_id),
         true <- poll.state != :draft do
      render_show(conn, poll, participant, nil)
    else
      _ -> render_invalid(conn)
    end
  end

  @spec answer(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def answer(conn, %{"poll_id" => poll_id} = params) do
    with {:ok, participant} <- session_participant(conn, poll_id),
         %{} = poll <- Polls.get_poll(participant.poll_id),
         true <- poll.state != :draft do
      # The form must have been rendered for the person of this session; only
      # the dates it showed are answered.
      result =
        with {:ok, shown} <- PublicLinks.verify_form_token(params["form"], participant) do
          Polls.answer_all(
            participant,
            answers_param(poll, params),
            [shown: shown] ++ remark_opts(params)
          )
        end

      case result do
        {:ok, participant} ->
          put_poll_locale(poll)

          conn
          |> put_flash(:info, dgettext("polls", "Your answers have been saved."))
          |> render_show(poll, participant, nil)

        {:error, reason} when reason in [:other_person, :options_changed] ->
          conn
          |> put_status(409)
          |> render_show(poll, participant, reason)

        # The page is shown with what the person has just chosen: an empty one,
        # saved again, would turn every date into a "no".
        {:error, :maybe_not_offered} ->
          conn
          |> put_status(422)
          |> assign(:form_answers, sent_answers(params))
          |> assign(:form_remark, sent_remark(params))
          |> render_show(Polls.get_poll(poll.id), participant, :maybe_not_offered)

        {:error, reason} ->
          conn
          |> put_status(422)
          |> render_show(poll, participant, reason)
      end
    else
      _ -> render_invalid(conn)
    end
  end

  defp answers_param(%{kind: :date}, %{"answers" => answers}) when is_map(answers), do: answers
  defp answers_param(%{kind: :date}, _params), do: %{}

  # The other kinds send the chosen options; everything else is a "no".
  defp answers_param(_poll, %{"choices" => choices}) when is_list(choices),
    do: for(id <- choices, is_binary(id), into: %{}, do: {id, "yes"})

  defp answers_param(_poll, _params), do: %{}

  defp sent_answers(%{"answers" => answers}) do
    for {id, answer} <- answers,
        value <- Keila.Polls.Vote.answers(),
        to_string(value) == answer,
        into: %{},
        do: {id, value}
  end

  defp sent_remark(%{"remark" => remark}) when is_binary(remark), do: remark
  defp sent_remark(_params), do: nil

  defp remark_opts(%{"remark" => remark}) when is_binary(remark), do: [remark: remark]
  defp remark_opts(_params), do: []

  defp render_show(conn, poll, participant, error) do
    put_poll_locale(poll)
    totals = Polls.totals(poll)
    open? = Polls.accepts_answers?(poll)
    counts_shown? = Polls.counts_shown?(poll)
    answers = Polls.answers_of(participant)

    render(conn, "show.html",
      poll: poll,
      participant: participant,
      answers: answers,
      form_answers: conn.assigns[:form_answers] || answers,
      form_remark: conn.assigns[:form_remark] || participant.remark,
      totals: totals,
      counts_shown?: counts_shown?,
      # For "Full", also while the numbers of an anonymous poll are hidden
      taken: if(open? or counts_shown?, do: Polls.taken_places(poll), else: %{}),
      best: Polls.best_option_ids(poll, totals),
      people:
        if(poll.show_names and not (poll.results_hidden and Polls.accepts_answers?(poll)),
          do: Polls.answers_by_person(poll),
          else: []
        ),
      open?: open?,
      form_token: PublicLinks.form_token(participant, Polls.shown_options(poll)),
      error: error
    )
  end

  defp put_poll_locale(poll) do
    locale = if poll.language in Keila.Events.Emails.languages(), do: poll.language, else: "en"
    Gettext.put_locale(KeilaWeb.Gettext.Backend, locale)
  end

  defp session_participant(conn, poll_id) do
    with {:ok, participant} <-
           PublicLinks.link_session_participant(
             conn,
             session_key(poll_id),
             &Polls.get_participant/1
           ),
         true <- to_string(participant.poll_id) == to_string(poll_id) do
      {:ok, participant}
    else
      _ -> :error
    end
  end

  defp session_key(poll_id), do: "poll_answer:" <> to_string(poll_id)

  defp render_invalid(conn) do
    conn
    |> put_status(404)
    |> render("invalid.html")
  end

  defp put_privacy_headers(conn, opts), do: PublicLinks.put_privacy_headers(conn, opts)

  defp rate_limit(conn, _opts) do
    if PublicLinks.within_limits?(person_bucket(conn)) do
      conn
    else
      conn
      |> put_status(429)
      |> render("rate_limited.html")
      |> halt()
    end
  end

  defp person_bucket(%{params: %{"participant_id" => id}})
       when is_binary(id) and byte_size(id) <= 64,
       do: "poll-link:" <> id

  defp person_bucket(%{params: %{"poll_id" => poll_id}} = conn) do
    case get_session(conn, session_key(poll_id)) do
      %{"participant_id" => id} -> "poll-answer:" <> to_string(id)
      _ -> nil
    end
  end

  defp person_bucket(_conn), do: nil
end
