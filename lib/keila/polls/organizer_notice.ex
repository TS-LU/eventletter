defmodule Keila.Polls.OrganizerNotice do
  @moduledoc """
  Tells the organisers of a poll about new answers. Off unless the poll has
  `notify_organizers`.

  The organisers are the members of the project with the role
  `:responsible` (ADR 0028) who have confirmed their account. An answer
  given or changed through a personal link marks the participant as
  `notice_pending`, in anonymous polls and open date polls the poll as a whole
  (`Keila.Polls.NoticeMark`). `run/1` collects the marks of each poll into
  one email per organiser, at most once an hour.

  The email is a system email: it needs no sender of the project and names
  no participant, only how many answered. For an anonymous poll it gives no
  number at all, only that there are new answers. For an open date poll it
  gives the number of all answers so far. Nothing is collected while
  sending is held (ADR 0036), so those answers are reported after the release.
  """
  use Keila.Repo
  use Gettext, backend: KeilaWeb.Gettext.Backend
  import Ecto.Query

  alias Keila.Auth
  alias Keila.Operations.Sending
  alias Keila.Polls.{NoticeMark, Open, OrganizerNoticeWorker, Participant, Poll}
  alias Keila.Projects
  alias Keila.Roles
  alias KeilaWeb.Router.Helpers, as: Routes

  @interval_seconds 3600
  @states [:open, :closed]

  @doc """
  Queues the emails for every poll that has new answers and was not reported
  within the last hour. Returns the number of emails.
  """
  @spec run(DateTime.t()) :: non_neg_integer()
  def run(now \\ DateTime.utc_now()) do
    if Sending.held?() do
      0
    else
      now = DateTime.truncate(now, :second)

      pending = from(p in Participant, where: p.notice_pending, select: p.poll_id)
      marked = from(m in NoticeMark, select: m.poll_id)

      from(p in due_query(now),
        where: p.id in subquery(pending) or p.id in subquery(marked),
        select: p.id
      )
      |> Repo.all()
      |> Enum.map(&collect(&1, now))
      |> Enum.sum()
    end
  end

  defp due_query(now) do
    before = DateTime.add(now, -@interval_seconds, :second)

    from(p in Poll,
      where: p.notify_organizers and p.state in ^@states,
      where: is_nil(p.organizers_notified_at) or p.organizers_notified_at <= ^before
    )
  end

  # One transaction per poll. Updating the poll first locks it, so a second run
  # finds it no longer due and answers to it wait until the marks are taken.
  defp collect(poll_id, now) do
    Repo.transaction(fn ->
      with {1, [project_id]} <- claim(poll_id, now),
           count when is_integer(count) <- take_marks(poll_id) do
        jobs =
          project_id
          |> recipients()
          |> Enum.map(
            &OrganizerNoticeWorker.new(%{
              "poll_id" => poll_id,
              "user_id" => &1.id,
              "count" => count
            })
          )

        Oban.insert_all(jobs)
        length(jobs)
      else
        _ -> Repo.rollback(:nothing_new)
      end
    end)
    |> case do
      {:ok, count} -> count
      {:error, :nothing_new} -> 0
    end
  end

  defp claim(poll_id, now) do
    from(p in due_query(now), where: p.id == ^poll_id, select: p.project_id)
    |> Repo.update_all(set: [organizers_notified_at: now])
  end

  # The number of people for the email, `0` for a poll that is marked as a whole
  # and does not know how many are new, or `nil` if there is nothing new.
  defp take_marks(poll_id) do
    {people, _} =
      from(p in Participant, where: p.poll_id == ^poll_id and p.notice_pending)
      |> Repo.update_all(set: [notice_pending: false])

    {marks, _} = from(m in NoticeMark, where: m.poll_id == ^poll_id) |> Repo.delete_all()

    cond do
      marks > 0 -> 0
      people > 0 -> people
      true -> nil
    end
  end

  @doc "The members of a project who are told about new answers."
  @spec recipients(Keila.Projects.Project.id()) :: [Keila.Auth.User.t()]
  def recipients(project_id) do
    case Projects.get_project(project_id) do
      nil ->
        []

      project ->
        for %{user: user, role: :responsible} <- Roles.members(project),
            not is_nil(user.activated_at),
            do: user
    end
  end

  @doc """
  Sends one email. Nothing is sent if the poll no longer asks for it, the user
  is no longer one of its organisers or all answers to an open date poll have
  been deleted.
  """
  @spec deliver(Poll.id(), Auth.User.id(), non_neg_integer()) :: :ok | :skipped
  def deliver(poll_id, user_id, count) do
    with %Poll{notify_organizers: true, state: state} = poll when state in @states <-
           Repo.get(Poll, poll_id),
         false <- answers_gone?(poll),
         %Auth.User{} = user <- Enum.find(recipients(poll.project_id), &(&1.id == user_id)) do
      project = Projects.get_project(poll.project_id)
      Gettext.put_locale(KeilaWeb.Gettext.Backend, user.locale || "en")

      config = Application.get_env(:keila, Keila.Auth.Emails, [])

      user
      |> build(project, poll, count)
      |> Swoosh.Email.from({Keila.SystemMail.name(), Keyword.fetch!(config, :from_email)})
      |> Keila.Mailer.deliver!(config)

      :ok
    else
      _ -> :skipped
    end
  end

  defp answers_gone?(poll),
    do: Open.answers_kept([poll])[poll.id] == false or Open.answer_counts([poll])[poll.id] == 0

  @doc "The email without its sender, in the current locale."
  @spec build(Auth.User.t(), Keila.Projects.Project.t(), Poll.t(), non_neg_integer()) ::
          Swoosh.Email.t()
  def build(user, project, %Poll{} = poll, count) do
    heading = dgettext("eventletter", "New answers")
    url = Routes.poll_url(KeilaWeb.Endpoint, :show, project.id, poll.id)
    {[news | _] = paragraphs, label} = content(poll, count)

    Swoosh.Email.new()
    |> Swoosh.Email.to(user.email)
    |> Swoosh.Email.subject(dgettext("eventletter", "New answers: %{title}", title: poll.title))
    |> Keila.SystemMail.put_bodies(%{
      heading: heading,
      paragraphs: paragraphs,
      action: {label, url},
      note:
        dgettext(
          "eventletter",
          "You get this email because you are responsible for the project “%{project}”. It comes at most once an hour. It can be switched off in the settings of the poll, then for everyone.",
          project: project.name
        ),
      preheader: news,
      one_time: false
    })
  end

  # Anonymous polls: no number, neither of new answers nor of all answers so
  # far. Either would let an organiser work out single answers.
  defp content(%Poll{anonymous: true} = poll, _count) do
    news = dgettext("eventletter", "There are new answers in “%{title}”.", title: poll.title)
    {[news], dgettext("eventletter", "View the poll")}
  end

  defp content(poll, count) do
    case Open.answer_counts([poll]) do
      %{} = open when map_size(open) == 0 -> invited_content(poll, count)
      open -> open_content(poll, open[poll.id])
    end
  end

  defp open_content(poll, answered) do
    news = dgettext("eventletter", "There are new answers in “%{title}”.", title: poll.title)

    so_far =
      dngettext(
        "eventletter",
        "One person has answered so far.",
        "%{count} people have answered so far.",
        answered
      )

    {[news, so_far], dgettext("eventletter", "View answers")}
  end

  defp invited_content(poll, count) do
    news =
      dngettext(
        "eventletter",
        "One person has answered or changed an answer in “%{title}”.",
        "%{count} people have answered or changed an answer in “%{title}”.",
        count,
        title: poll.title
      )

    {answered, total} = progress(poll)

    # An empty list of people has no share to report.
    share =
      if total > 0 do
        dgettext("eventletter", "%{answered} of %{total} people on the list have answered.",
          answered: answered,
          total: total
        )
      end

    {Enum.reject([news, share], &is_nil/1), dgettext("eventletter", "View answers")}
  end

  defp progress(%Poll{id: poll_id}) do
    from(p in Participant,
      where: p.poll_id == ^poll_id and not is_nil(p.contact_id),
      select: {count(p.answered_at), count(p.id)}
    )
    |> Repo.one()
  end
end
