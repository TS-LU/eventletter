defmodule Keila.Operations.NoticeWorker do
  @moduledoc """
  Tells the administrators of the instance that sending was held or released,
  or that maintenance started or ended (ADR 0036), or that the backup was
  downloaded (ADR 0024). The email has no contents of the instance.
  """

  use Oban.Worker, queue: :system_mailer, max_attempts: 5
  use Gettext, backend: KeilaWeb.Gettext.Backend
  import Swoosh.Email, except: [new: 0, new: 1]

  @impl true
  def perform(%Oban.Job{args: %{"user_id" => user_id, "kind" => kind} = args}) do
    case Keila.Auth.get_user(user_id) do
      nil ->
        {:cancel, :user_not_found}

      user ->
        Gettext.put_locale(user.locale || "en")

        Swoosh.Email.new()
        |> to(user.email)
        |> subject(subject_of(kind))
        |> text_body(body_of(kind, args))
        |> from({"EventLetter", from_email()})
        |> Keila.Mailer.deliver!(config())

        :ok
    end
  end

  defp subject_of("held"), do: dgettext("eventletter", "Sending is held")
  defp subject_of("released"), do: dgettext("eventletter", "Sending is released")

  defp subject_of("maintenance_on"), do: dgettext("eventletter", "Maintenance started")
  defp subject_of("maintenance_off"), do: dgettext("eventletter", "Maintenance ended")

  defp subject_of("backup_downloaded"),
    do: dgettext("eventletter", "The backup was downloaded")

  defp body_of("backup_downloaded", %{"by" => by, "at" => at}) do
    {:ok, at, _} = DateTime.from_iso8601(at)

    dgettext(
      "eventletter",
      "The encrypted backup of this instance was downloaded by %{email} on %{time} (UTC). The file can only be opened with the private key that belongs to the public key on the server. If this download was not expected, change the password of that account and check the page \"Backups\".",
      email: by,
      time: Calendar.strftime(at, "%d.%m.%Y %H:%M")
    )
  end

  defp body_of(kind, _args), do: body_of(kind)

  defp body_of("maintenance_on"),
    do:
      dgettext(
        "eventletter",
        "This instance is in maintenance. Visitors see a maintenance page and nothing is sent. Sign in as an administrator to end it."
      )

  defp body_of("maintenance_off"),
    do: dgettext("eventletter", "The maintenance of this instance has ended.")

  defp body_of("held"),
    do:
      dgettext(
        "eventletter",
        "Sending of this instance has been held. No newsletters, invitations or reminders leave it until it is released. You see the reason when you sign in."
      )

  defp body_of("released"),
    do: dgettext("eventletter", "Sending of this instance has been released.")

  defp config(), do: Application.get_env(:keila, Keila.Auth.Emails, [])

  defp from_email(), do: Keyword.fetch!(config(), :from_email)
end
