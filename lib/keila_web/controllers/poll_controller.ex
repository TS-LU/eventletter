defmodule KeilaWeb.PollController do
  @moduledoc """
  Organiser screens of date polls (ADR 0007): list, create and edit polls
  with their dates, add invitees, see the results, close the poll with the
  chosen date and create the event from it.
  """
  use KeilaWeb, :controller

  alias Keila.Polls
  alias Keila.Polls.EmailPreview
  alias KeilaWeb.PollView

  plug :authorize when action not in [:index, :new, :create]
  plug :require_admin when action in [:export]

  def index(conn, params) do
    archived? = params["archived"] == "true"
    polls = Polls.list_project_polls(current_project(conn).id, archived: archived?)

    conn
    |> assign(:polls, polls)
    |> assign(:counts, Polls.participant_counts(polls))
    |> assign(:best, Polls.best_options(polls))
    |> assign(:archived?, archived?)
    |> put_meta(:title, dgettext("polls", "Polls"))
    |> render("index.html")
  end

  def new(conn, params) do
    poll = %{Polls.new_poll(current_project(conn).id) | kind: parse_kind(params["kind"])}
    render_form(conn, Ecto.Changeset.change(poll), :new)
  end

  # An unknown kind is a date poll.
  defp parse_kind(kind),
    do: Enum.find(Keila.Polls.Poll.kinds(), :date, &(to_string(&1) == kind))

  def create(conn, %{"poll" => params} = all_params) do
    project = current_project(conn)
    segment_ids = List.wrap(params["segment_ids"])
    kind = parse_kind(params["kind"])
    empty = fn -> %{Polls.new_poll(project.id) | kind: kind} end

    with {:ok, parsed} <- PollView.parse_params(params, kind),
         {:ok, poll} <- Polls.create_poll_with_invitees(project.id, parsed, segment_ids) do
      to =
        if all_params["next"] == "preview",
          do: Routes.poll_path(conn, :preview, project.id, poll.id),
          else: Routes.poll_path(conn, :show, project.id, poll.id)

      conn
      |> KeilaWeb.DossierPicker.save(:poll, poll)
      |> redirect(to: to)
    else
      {:error, :invalid_form} ->
        conn
        |> put_status(400)
        |> put_flash(:error, PollView.error_message(:invalid_form))
        |> assign(:selected_segments, segment_ids)
        |> render_form(Ecto.Changeset.change(empty.()), :new)

      {:error, changeset} ->
        conn
        |> assign(:selected_segments, segment_ids)
        |> render_form(changeset, :new)
    end
  end

  # Preview and invite (ADR 0011, step 3): email preview, test email and the
  # check before sending, then opening and inviting with one click.
  def preview(conn, params) do
    poll = conn.assigns.poll
    kind = EmailPreview.parse_kind(params["kind"])
    width = if params["width"] == "phone", do: :phone, else: :desktop

    conn
    |> assign(:kind, kind)
    |> assign(:width, width)
    |> assign(:preview, EmailPreview.render(poll, kind))
    |> assign(:check, EmailPreview.send_check(poll))
    |> put_meta(:title, dgettext("polls", "Preview and invite"))
    |> render("preview.html")
  end

  def test_email(conn, params) do
    poll = conn.assigns.poll
    kind = EmailPreview.parse_kind(params["kind"])
    email = conn.assigns.current_user.email
    back = Routes.poll_path(conn, :preview, poll.project_id, poll.id, kind: kind)

    case EmailPreview.send_test(poll, kind, email) do
      :ok ->
        conn
        |> put_flash(
          :info,
          dgettext("polls", "A test email is being sent to %{email}.", email: email)
        )
        |> redirect(to: back)

      {:error, reason} ->
        conn
        |> put_flash(:error, PollView.error_message(reason))
        |> redirect(to: back)
    end
  end

  def start(conn, _params) do
    poll = conn.assigns.poll
    back = Routes.poll_path(conn, :preview, poll.project_id, poll.id)

    with [] <- EmailPreview.send_check(poll).problems,
         {:ok, poll} <- if(poll.state == :draft, do: Polls.open_poll(poll), else: {:ok, poll}),
         {:ok, count} <- Polls.Mailer.send_invitations(poll) do
      conn
      |> put_flash(
        :info,
        dngettext(
          "polls",
          "The poll is running. %{count} invitation is being sent.",
          "The poll is running. %{count} invitations are being sent.",
          count
        )
      )
      |> redirect(to: show_path(conn, poll))
    else
      [problem | _] ->
        conn |> put_flash(:error, PollView.error_message(problem)) |> redirect(to: back)

      {:error, reason} ->
        conn |> put_flash(:error, PollView.error_message(reason)) |> redirect(to: back)
    end
  end

  def show(conn, params) do
    poll = conn.assigns.poll
    totals = Polls.totals(poll)

    participants = Polls.get_poll_participants(poll)
    delivery = Polls.delivery_statuses(poll, participants)

    conn
    |> assign(:participants, participants)
    |> assign(:delivery, delivery)
    |> assign(:delivery_failed?, params["delivery"] == "failed")
    |> assign(:delivery_failed_count, Enum.count(delivery, fn {_id, s} -> s == :failed end))
    |> assign(:uninvited_count, length(Polls.Mailer.uninvited(poll)))
    |> assign(:reminder_count, length(Polls.Mailer.manual_reminder_recipients(poll)))
    |> assign(:answers, Map.new(Polls.answers_by_person(poll), fn {p, a} -> {p.id, a} end))
    |> assign(:totals, totals)
    |> assign(:counts_shown?, Polls.counts_shown?(poll))
    |> assign(:best, Polls.best_option_ids(poll, totals))
    |> assign(:recommendation, Polls.Recommendation.explain(poll, totals))
    |> assign(:sort, if(params["sort"] == "agreement", do: "agreement", else: "date"))
    |> put_meta(:title, poll.title)
    |> render("show.html")
  end

  # Answers entered by an organiser, for example after a phone call (ADR 0011)
  def edit_answers(conn, %{"participant_id" => participant_id}) do
    poll = conn.assigns.poll

    with %{} = participant <- poll_participant(poll, participant_id),
         true <- PollView.can_enter_answers?(poll) do
      render_answers_form(conn, participant, Polls.answers_of(participant), nil)
    else
      _ -> error_redirect(conn, poll, if(poll.anonymous, do: :anonymous, else: :poll_closed))
    end
  end

  def save_answers(conn, %{"participant_id" => participant_id} = params) do
    poll = conn.assigns.poll
    answers = if is_map(params["answers"]), do: params["answers"], else: %{}

    with %{} = participant <- poll_participant(poll, participant_id),
         {:ok, participant} <-
           Polls.enter_answers(poll, participant, answers,
             remark: params["remark"],
             shown: decode_shown(params["shown"])
           ) do
      conn
      |> put_flash(
        :info,
        dgettext("polls", "Answers of %{name} saved.",
          name: PollView.contact_name(participant.contact)
        )
      )
      |> redirect(to: show_path(conn, poll))
    else
      nil ->
        error_redirect(conn, poll, :not_found)

      {:error, reason} when reason in [:invalid_answer, :maybe_not_offered] ->
        participant = poll_participant(poll, participant_id)

        conn
        |> put_status(422)
        |> assign(:poll, Polls.get_poll(poll.id))
        |> render_answers_form(participant, answers, reason, params["remark"])

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  defp decode_shown(value) when is_binary(value) do
    case Jason.decode(value) do
      {:ok, shown} when is_list(shown) -> shown
      _ -> nil
    end
  end

  defp decode_shown(_), do: nil

  defp poll_participant(poll, participant_id) do
    poll
    |> Polls.get_poll_participants()
    |> Enum.find(&(to_string(&1.id) == to_string(participant_id) and &1.contact))
  end

  defp render_answers_form(conn, participant, answers, error, remark \\ nil) do
    conn
    |> assign(:participant, participant)
    |> assign(:answers, Map.new(answers, fn {k, v} -> {to_string(k), to_string(v)} end))
    |> assign(:error, error)
    |> assign(:remark, if(is_binary(remark), do: remark, else: participant.remark))
    |> put_meta(:title, dgettext("polls", "Enter answers"))
    |> render("answers.html")
  end

  def edit(conn, _params) do
    render_form(conn, Ecto.Changeset.change(conn.assigns.poll), :edit)
  end

  def update(conn, %{"poll" => params}) do
    poll = conn.assigns.poll

    with {:ok, parsed} <- PollView.parse_params(params, poll.kind),
         {:ok, poll} <- Polls.update_poll(poll, parsed) do
      conn
      |> put_flash(:info, dgettext("polls", "Poll saved."))
      |> KeilaWeb.DossierPicker.save(:poll, poll)
      |> redirect(to: show_path(conn, poll))
    else
      {:error, :invalid_form} ->
        conn
        |> put_status(400)
        |> put_flash(:error, PollView.error_message(:invalid_form))
        |> render_form(Ecto.Changeset.change(poll), :edit)

      {:error, %Ecto.Changeset{} = changeset} ->
        render_form(conn, changeset, :edit)

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  def open(conn, _params) do
    poll = conn.assigns.poll

    case Polls.open_poll(poll) do
      {:ok, poll} ->
        conn
        |> put_flash(:info, dgettext("polls", "The poll is open for answers."))
        |> redirect(to: show_path(conn, poll))

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  def close(conn, params) do
    poll = conn.assigns.poll
    option_id = if params["option_id"] in [nil, ""], do: nil, else: params["option_id"]

    case Polls.close_poll(poll, option_id) do
      {:ok, poll} ->
        conn
        |> put_flash(:info, dgettext("polls", "The poll is closed."))
        |> redirect(to: show_path(conn, poll))

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  def create_event(conn, _params) do
    poll = conn.assigns.poll

    case Polls.create_event(poll, actor(conn)) do
      {:ok, event} ->
        conn
        |> put_flash(
          :info,
          dgettext("polls", "Draft event created. Check it and send the invitations.")
        )
        |> redirect(to: Routes.event_path(conn, :show, poll.project_id, event.id))

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  # Fixing the date in one step (ADR 0011): a confirmation page, then one post.
  def fix(conn, params) do
    poll = conn.assigns.poll
    option = Enum.find(poll.options, &(to_string(&1.id) == params["option_id"]))

    if is_nil(option) or poll.state not in [:open, :closed] or poll.kind != :date do
      error_redirect(conn, poll, if(option, do: :invalid_state, else: :unknown_option))
    else
      changes? = Polls.changes_date?(poll, option.id)
      totals = Polls.totals(poll)

      conn
      |> assign(:option, option)
      |> assign(:changes_date?, changes?)
      |> assign(:previous_option, Enum.find(poll.options, &(&1.id == poll.chosen_option_id)))
      |> assign(:invited_event, if(changes?, do: Polls.invited_event(poll)))
      |> assign(:participants, Polls.get_poll_participants(poll))
      |> assign(:answers, Map.new(Polls.answers_by_person(poll), fn {p, a} -> {p.id, a} end))
      |> assign(:totals, totals)
      |> assign(:comparison, Polls.Recommendation.compare(poll, totals, option))
      |> assign(:recipient_count, length(Polls.Mailer.date_fixed_recipients(poll)))
      |> put_meta(:title, dgettext("polls", "Choose this date"))
      |> render("fix.html")
    end
  end

  def post_fix(conn, params) do
    poll = conn.assigns.poll

    opts = [
      create_event: params["create_event"] == "true",
      inform: params["inform"] == "true"
    ]

    case Polls.fix_date(poll, params["option_id"], opts, actor(conn)) do
      {:ok, %{event: nil, moved_event: true, informed: informed}} ->
        conn
        |> put_flash(
          :info,
          fixed_message(informed) <>
            " " <> dgettext("polls", "The draft event has moved to the new date.")
        )
        |> redirect(to: show_path(conn, poll))

      {:ok, %{event: nil, informed: informed}} ->
        conn
        |> put_flash(:info, fixed_message(informed))
        |> redirect(to: show_path(conn, poll))

      {:ok, %{event: event, informed: informed}} ->
        conn
        |> put_flash(
          :info,
          fixed_message(informed) <>
            " " <> dgettext("polls", "Draft event created. Check it and send the invitations.")
        )
        |> redirect(to: Routes.event_path(conn, :show, poll.project_id, event.id))

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  defp fixed_message(0), do: dgettext("polls", "The date is fixed and the poll is closed.")

  defp fixed_message(count),
    do:
      dngettext(
        "polls",
        "The date is fixed and the poll is closed. %{count} person is being informed.",
        "The date is fixed and the poll is closed. %{count} people are being informed.",
        count
      )

  def remind_now(conn, _params) do
    poll = conn.assigns.poll

    case Polls.Mailer.remind_now(poll) do
      {:ok, count} ->
        conn
        |> put_flash(
          :info,
          dngettext(
            "polls",
            "%{count} reminder is being sent.",
            "%{count} reminders are being sent.",
            count
          )
        )
        |> redirect(to: show_path(conn, poll))

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  def copy(conn, _params) do
    poll = conn.assigns.poll

    case Polls.copy_poll(poll) do
      {:ok, copy} ->
        conn
        |> put_flash(
          :info,
          dgettext(
            "polls",
            "New draft created from this poll. Add the dates and check the settings."
          )
        )
        |> redirect(to: Routes.poll_path(conn, :edit, copy.project_id, copy.id))

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  def archive(conn, _params) do
    poll = conn.assigns.poll

    case Polls.archive_poll(poll) do
      {:ok, _} -> redirect(conn, to: Routes.poll_path(conn, :index, poll.project_id))
      {:error, reason} -> error_redirect(conn, poll, reason)
    end
  end

  def delete(conn, _params) do
    poll = conn.assigns.poll

    case Polls.delete_poll(poll) do
      :ok -> redirect(conn, to: Routes.poll_path(conn, :index, poll.project_id))
      {:error, reason} -> error_redirect(conn, poll, reason)
    end
  end

  def invite(conn, params) do
    poll = conn.assigns.poll
    segment_ids = List.wrap(params["segment_ids"])

    invitees =
      if params["preview"] == "true",
        do:
          Polls.preview_invitees(poll, segment_ids,
            include_inactive: params["include_inactive"] == "true"
          )

    conn
    |> assign(:segments, Keila.Contacts.get_project_segments(poll.project_id))
    |> assign(:selected_segments, segment_ids)
    |> assign(:invitees, invitees)
    |> put_meta(:title, dgettext("polls", "Add invitees"))
    |> render("invite.html")
  end

  def export(conn, params) do
    poll = conn.assigns.poll
    back = show_path(conn, poll)

    KeilaWeb.ListExport.run(conn, params, back, "poll_results", poll.id, fn conn ->
      sheets = [{dgettext("eventletter", "Poll"), Polls.results_table(poll)}]
      KeilaWeb.TableDownload.send_table(conn, params["format"], "poll_#{poll.id}", sheets)
    end)
  end

  def send_invitations(conn, _params) do
    poll = conn.assigns.poll

    case Polls.Mailer.send_invitations(poll) do
      {:ok, count} ->
        conn
        |> put_flash(
          :info,
          dngettext(
            "polls",
            "%{count} invitation is being sent.",
            "%{count} invitations are being sent.",
            count
          )
        )
        |> redirect(to: show_path(conn, poll))

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  def add_participants(conn, params) do
    poll = conn.assigns.poll

    case Polls.add_participants(poll, List.wrap(params["contact_ids"])) do
      {:ok, count} ->
        conn
        |> put_flash(
          :info,
          dngettext("polls", "%{count} contact added.", "%{count} contacts added.", count)
        )
        |> redirect(to: show_path(conn, poll))

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  def mark_delivery(conn, %{"participant_id" => participant_id} = params) do
    poll = conn.assigns.poll
    failed? = params["failed"] == "true"

    case Polls.set_delivery_failed(poll, participant_id, failed?, actor(conn)) do
      {:ok, _} ->
        conn
        |> put_flash(
          :info,
          if(failed?,
            do: dgettext("eventletter", "Marked: the email did not arrive."),
            else: dgettext("eventletter", "The mark was removed.")
          )
        )
        |> redirect(to: show_path(conn, poll))

      {:error, reason} ->
        error_redirect(conn, poll, reason)
    end
  end

  # The list of a helper list to print and hang up.
  def roster(conn, _params) do
    poll = conn.assigns.poll

    if poll.kind == :helpers do
      participants = Polls.get_poll_participants(poll)

      conn
      |> put_resp_header("cache-control", "no-store")
      |> assign(:participants, participants)
      |> assign(:answers, Polls.answers_by_person(poll))
      |> put_root_layout(false)
      |> put_layout(false)
      |> render("roster.html")
    else
      redirect(conn, to: show_path(conn, poll))
    end
  end

  def remove_participant(conn, %{"participant_id" => participant_id}) do
    poll = conn.assigns.poll

    case Polls.remove_participant(poll, participant_id) do
      :ok -> redirect(conn, to: show_path(conn, poll))
      {:error, reason} -> error_redirect(conn, poll, reason)
    end
  end

  defp render_form(conn, changeset, mode) do
    project = current_project(conn)

    conn
    |> assign(:changeset, changeset)
    |> assign(:mode, mode)
    |> assign(:senders, Keila.Mailings.get_project_senders(project.id))
    |> assign(:templates, Keila.Templates.get_project_templates(project.id))
    |> assign(:segments, Keila.Contacts.get_project_segments(project.id))
    |> assign(
      :events,
      if(Ecto.Changeset.get_field(changeset, :kind) == :helpers,
        do: Keila.Events.get_project_events(project.id, period: :all),
        else: []
      )
    )
    |> assign(:selected_segments, conn.assigns[:selected_segments] || [])
    |> assign(
      :answered_option_ids,
      if(mode == :edit,
        do: Polls.answered_option_ids(changeset.data),
        else: MapSet.new()
      )
    )
    |> assign(:answered?, mode == :edit and Polls.answered?(changeset.data))
    |> put_meta(
      :title,
      if(mode == :edit, do: dgettext("polls", "Edit poll"), else: dgettext("polls", "New poll"))
    )
    |> render("form.html")
  end

  defp error_redirect(conn, poll, reason) do
    conn
    |> put_flash(:error, PollView.error_message(reason))
    |> redirect(to: show_path(conn, poll))
  end

  defp authorize(conn, _opts) do
    case Polls.get_project_poll(current_project(conn).id, conn.path_params["id"]) do
      nil -> raise KeilaWeb.NotFoundError
      poll -> assign(conn, :poll, poll)
    end
  end

  defp require_admin(conn, _opts) do
    if conn.assigns[:is_admin?], do: conn, else: raise(KeilaWeb.NotFoundError)
  end

  defp actor(conn), do: {:user, conn.assigns.current_user.id}

  defp show_path(conn, poll),
    do: Routes.poll_path(conn, :show, current_project(conn).id, poll.id)

  defp current_project(conn), do: conn.assigns.current_project
end
