defmodule KeilaWeb.PublicPollController do
  @moduledoc """
  Public answer pages of date polls (ADR 0007).

  Works like the reply pages of events: `GET /p/:participant_id/:link_version/:hmac`
  only checks the link, stores the participant in a short-lived, poll-scoped
  session entry and redirects to `/p/r/:poll_id`. Mail scanners that open the
  link cannot answer. Answers are `POST` requests with CSRF protection and
  the rate limits of `KeilaWeb.PublicLinks`.

  A date poll can offer to compare its dates with the calendar of the person
  (ADR 0038). It is a `POST` of the same form to its own address.
  """
  use KeilaWeb, :controller

  require Logger

  alias Keila.Polls
  alias Keila.Polls.CalendarCheck
  alias KeilaWeb.{LoginBrake, PublicLinks}

  plug :put_privacy_headers
  plug :rate_limit when action in [:link, :answer, :calendar]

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
    # An address that was pasted and then not compared is not used for anything
    {url, conn} = take_calendar_url(conn)
    params = Map.delete(params, "calendar_url")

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
          |> put_flash(:info, saved_message(url))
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

  @doc """
  The address of a comparison opened again, from the address bar, a bookmark or
  a restored tab. It leads to the answer page.
  """
  @spec calendar_page(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def calendar_page(conn, %{"poll_id" => poll_id}),
    do: redirect(conn, to: Routes.public_poll_path(conn, :show, poll_id))

  @doc """
  Compares the dates with the calendar behind an address, once and only with
  consent. Nothing is saved, and the address appears neither in the page nor in
  a log. The chosen answers and the remark are shown again as they were sent.
  """
  @spec calendar(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def calendar(conn, %{"poll_id" => poll_id} = params) do
    {url, conn} = take_calendar_url(conn)
    params = Map.delete(params, "calendar_url")

    with {:ok, participant} <- session_participant(conn, poll_id),
         %{} = poll <- Polls.get_poll(participant.poll_id),
         true <- poll.state != :draft,
         true <- not is_nil(CalendarCheck.offer(poll)) do
      # A poll that has ended meanwhile shows its usual page
      if Polls.accepts_answers?(poll),
        do: check_form(conn, poll, participant, params, url),
        else: render_show(conn, poll, participant, nil)
    else
      _ -> render_invalid(conn)
    end
  end

  # The form must belong to the person and show the current dates.
  defp check_form(conn, poll, participant, params, url) do
    case PublicLinks.verify_form_token(params["form"], participant) do
      {:ok, shown} ->
        current = Polls.shown_options(poll)
        unchanged = for [id, _] = option <- shown, option in current, into: MapSet.new(), do: id

        conn =
          conn
          |> assign(:form_answers, Map.filter(sent_answers(params), &(elem(&1, 0) in unchanged)))
          |> assign(:form_remark, sent_remark(params))

        if shown == current do
          compare(conn, poll, participant, params, url)
        else
          message = {:form, error_message(:options_changed)}
          render_comparison(conn, 409, poll, participant, message: message)
        end

      {:error, :other_person} ->
        conn
        |> put_status(409)
        |> render_show(poll, participant, :other_person)
    end
  end

  defp error_message(reason), do: KeilaWeb.PublicPollView.error_message(reason)

  defp compare(conn, poll, participant, params, url) do
    cond do
      # The box is shown locked in the demo; this is for a direct request
      Keila.Demo.enabled?() ->
        render_comparison(conn, 403, poll, participant, [])

      url == "" ->
        render_comparison(conn, 200, poll, participant, message: :empty)

      params["calendar_consent"] != "true" ->
        render_comparison(conn, 422, poll, participant, message: :consent)

      true ->
        case CalendarCheck.compare(participant, poll, url, network(conn)) do
          {:ok, result} ->
            render_comparison(conn, 200, poll, participant, result: result)

          {:error, reason} ->
            status = if reason == :busy, do: 429, else: 422
            render_comparison(conn, status, poll, participant, message: {:error, reason})
        end
    end
  end

  defp render_comparison(conn, status, poll, participant, assigns) do
    put_poll_locale(poll)

    conn
    |> assign(:calendar_message, assigns[:message])
    |> assign(:calendar_result, assigns[:result])
    |> put_status(status)
    |> render_show(poll, participant, nil)
  end

  # For the limit of fetches at once. Without the address of the visitor only
  # the limits per person and for the instance count.
  defp network(conn) do
    case LoginBrake.client_ip(conn) do
      nil ->
        warn_unknown_address()
        nil

      ip ->
        LoginBrake.network(ip)
    end
  end

  # At most once an hour.
  defp warn_unknown_address do
    if match?({:ok, _}, ExRated.check_rate("poll-calendar-no-ip", 60 * 60_000, 1)) do
      Logger.warning(
        "Calendar comparisons cannot be limited per network: the address is unknown. Set TRUSTED_PROXIES."
      )
    end
  end

  # The address is a secret. It is taken out of the request at once, so that no
  # error report of the page can contain it.
  defp take_calendar_url(conn) do
    url =
      case conn.body_params do
        %{"calendar_url" => url} when is_binary(url) -> String.trim(url)
        _ -> ""
      end

    {url,
     %{
       conn
       | params: Map.delete(conn.params, "calendar_url"),
         body_params: Map.delete(conn.body_params, "calendar_url")
     }}
  end

  defp saved_message(""), do: dgettext("polls", "Your answers have been saved.")

  defp saved_message(_url),
    do: dgettext("polls", "Your answers have been saved. The calendar was not compared.")

  defp answers_param(%{kind: :date}, %{"answers" => answers}) when is_map(answers), do: answers
  defp answers_param(%{kind: :date}, _params), do: %{}

  # The other kinds send the chosen options; everything else is a "no".
  defp answers_param(_poll, %{"choices" => choices}) when is_list(choices),
    do: for(id <- choices, is_binary(id), into: %{}, do: {id, "yes"})

  defp answers_param(_poll, _params), do: %{}

  defp sent_answers(%{"answers" => answers}) when is_map(answers) do
    for {id, answer} <- answers,
        value <- Keila.Polls.Vote.answers(),
        to_string(value) == answer,
        into: %{},
        do: {id, value}
  end

  # Nothing chosen yet, as when somebody compares first
  defp sent_answers(_params), do: %{}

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
      calendar: calendar_box(conn, poll, open?),
      error: error
    )
  end

  # What the box to compare with a calendar needs, or nil without one
  defp calendar_box(conn, poll, true = _open?) do
    if project = CalendarCheck.offer(poll) do
      %{
        project: project,
        message: conn.assigns[:calendar_message],
        result: conn.assigns[:calendar_result],
        locked?: Keila.Demo.enabled?()
      }
    end
  end

  defp calendar_box(_conn, _poll, false), do: nil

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

  # Comparisons have counters of their own (`Keila.Polls.CalendarLimit`), which
  # are forgotten after 15 minutes. The ones here are kept for up to a day, so
  # only the limit of all public pages applies.
  defp person_bucket(%{private: %{phoenix_action: :calendar}}), do: nil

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
