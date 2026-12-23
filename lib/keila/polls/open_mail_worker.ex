defmodule Keila.Polls.OpenMailWorker do
  @moduledoc """
  Writes one email to a person who answered an open date poll, see
  `Keila.Polls.OpenMailer`. The job holds only the id of the notification.
  """
  use Oban.Worker, queue: :system_mailer, max_attempts: 5

  alias Keila.Polls.OpenMailer

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"notification_id" => id}}) do
    # During maintenance no mail goes out, the job waits
    if Keila.Operations.Maintenance.enabled?(),
      do: {:snooze, 300},
      else: OpenMailer.deliver(id)
  end
end
