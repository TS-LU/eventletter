defmodule KeilaWeb.PollController do
  @moduledoc """
  Organiser screens of date polls (ADR 0007): list, create and edit polls
  with their dates, add invitees, see the results, close the poll with the
  chosen date and create the event from it.
  """
  use KeilaWeb, :controller

  plug KeilaWeb.PollsEnabledPlug

  alias Keila.Polls
  alias Keila.Polls.Poll
  alias KeilaWeb.PollView

  plug :authorize when action not in [:index, :new, :create]

  def index(conn, params) do
    archived? = params["archived"] == "true"
    polls = Polls.list_project_polls(current_project(conn).id, archived: archived?)

    conn
    |> assign(:polls, polls)
    |> assign(:counts, Polls.participant_counts(polls))
    |> assign(:archived?, archived?)
    |> put_meta(:title, dgettext("polls", "Date polls"))
    |> render("index.html")
  end

  def new(conn, _params) do
    render_form(conn, Ecto.Changeset.change(%Poll{options: []}), :new)
  end

  def create(conn, %{"poll" => params}) do
    project = current_project(conn)

    case Polls.create_poll(project.id, PollView.parse_params(params)) do
      {:ok, poll} ->
        redirect(conn, to: Routes.poll_path(conn, :show, project.id, poll.id))

      {:error, changeset} ->
        render_form(conn, changeset, :new)
    end
  end

  def show(conn, _params) do
    poll = conn.assigns.poll
    totals = Polls.totals(poll)

    conn
    |> assign(:participants, Polls.get_poll_participants(poll))
    |> assign(:answers, Map.new(Polls.answers_by_person(poll), fn {p, a} -> {p.id, a} end))
    |> assign(:totals, totals)
    |> assign(:best, Polls.best_option_ids(totals))
    |> put_meta(:title, poll.title)
    |> render("show.html")
  end

  def edit(conn, _params) do
    render_form(conn, Ecto.Changeset.change(conn.assigns.poll), :edit)
  end

  def update(conn, %{"poll" => params}) do
    poll = conn.assigns.poll

    case Polls.update_poll(poll, PollView.parse_params(params)) do
      {:ok, poll} ->
        conn
        |> put_flash(:info, dgettext("polls", "Poll saved."))
        |> redirect(to: show_path(conn, poll))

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

  defp actor(conn), do: {:user, conn.assigns.current_user.id}

  defp show_path(conn, poll),
    do: Routes.poll_path(conn, :show, current_project(conn).id, poll.id)

  defp current_project(conn), do: conn.assigns.current_project
end
