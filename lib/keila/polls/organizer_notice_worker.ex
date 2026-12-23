defmodule Keila.Polls.OrganizerNoticeWorker do
  @moduledoc """
  Sends the emails of `Keila.Polls.OrganizerNotice`. Without arguments it is
  the periodic run that collects new answers, otherwise it sends one email.
  """
  use Oban.Worker, queue: :system_mailer, max_attempts: 5

  alias Keila.Polls.OrganizerNotice

  @impl true
  def perform(%Oban.Job{args: %{"poll_id" => poll_id, "user_id" => user_id, "count" => count}}) do
    # Held or in maintenance: the job waits
    if Keila.Operations.Sending.held?() do
      {:snooze, 300}
    else
      OrganizerNotice.deliver(poll_id, user_id, count)
      :ok
    end
  end

  def perform(%Oban.Job{}) do
    OrganizerNotice.run()
    :ok
  end
end
