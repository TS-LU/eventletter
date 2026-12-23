defmodule KeilaWeb.OpenPollNotice.Texts do
  @moduledoc """
  The privacy notice of open date polls.

  People answer after reading these sentences. Change one only after a legal
  review, and keep it in line with what the application does: the times in it
  come from `Keila.Polls.Open`, and they are given with "about" because the job
  that deletes runs once an hour.

  A poll without a sender takes no email address, so the sentences about the
  address are left out there.
  """
  @behaviour KeilaWeb.OpenPollNotice

  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Polls.Open
  alias Keila.Privacy
  alias KeilaWeb.OpenPollPage

  @impl true
  def first_level(poll, settings, project) do
    main =
      [
        purpose(project),
        dgettext(
          "polls",
          "The organisers of this poll see your answer, other participants do not."
        ),
        Open.emails?(poll) && email_use(settings),
        end_and_deletion(poll, settings),
        dgettext(
          "polls",
          "With your personal link you can change your answer until the poll ends and delete it at any time."
        )
      ]
      |> Enum.filter(& &1)
      |> Enum.join(" ")

    [main | counts(settings)]
  end

  @impl true
  def objection(_poll, _settings, project) do
    dgettext(
      "polls",
      "You can object to this processing at any time on grounds relating to your particular situation. To do so, write to %{contact}.",
      contact: contact(project)
    )
  end

  @impl true
  def second_level(poll, settings, project) do
    emails? = Open.emails?(poll)

    [
      {dgettext("events", "Who is responsible"), responsible(project)},
      {dgettext("events", "Why and on what basis"), basis(project, emails?)},
      {dgettext("polls", "Who receives your details"), recipients(settings, project)},
      emails? && {dgettext("polls", "Email address"), email_address()},
      {dgettext("polls", "Protection against misuse"), [misuse()]},
      {dgettext("events", "How long we keep your data"), retention(poll, settings, emails?)},
      {dgettext("polls", "Backups"), [backups()]},
      {dgettext("events", "Your rights"), rights(project)},
      {dgettext("polls", "Your right to object"), [objection(poll, settings, project)]},
      {dgettext("polls", "Complaints"), [complaint(project)]}
    ]
    |> Enum.filter(& &1)
  end

  # ---------------------------------------------------------------------------

  defp purpose(project) do
    dgettext(
      "polls",
      "%{organisation} processes your name or initials and your answers to find a common date (legitimate interest, Art. 6(1)(f) GDPR).",
      organisation: organisation(project)
    )
  end

  defp email_use(settings) do
    case Open.address_days(settings) do
      0 ->
        dgettext(
          "polls",
          "Your email address is optional. We use it only for the messages that you choose below, never for advertising or later invitations, and delete it shortly after the end of the poll."
        )

      days ->
        dngettext(
          "polls",
          "Your email address is optional. We use it only for the messages that you choose below, never for advertising or later invitations, and delete it about %{count} day after the end of the poll at the latest.",
          "Your email address is optional. We use it only for the messages that you choose below, never for advertising or later invitations, and delete it about %{count} days after the end of the poll at the latest.",
          days
        )
    end
  end

  defp end_and_deletion(poll, %{retention_days: 0}) do
    dgettext(
      "polls",
      "The poll ends at the latest on %{date}, and we delete your answer shortly after that.",
      date: end_text(poll)
    )
  end

  defp end_and_deletion(poll, settings) do
    dngettext(
      "polls",
      "The poll ends at the latest on %{date}; we delete your answer about %{count} day after that at the latest.",
      "The poll ends at the latest on %{date}; we delete your answer about %{count} days after that at the latest.",
      settings.retention_days,
      date: end_text(poll)
    )
  end

  defp counts(%{show_totals: false}), do: []

  defp counts(_settings) do
    [
      dgettext(
        "polls",
        "After the poll has ended, everybody with the link sees how many people can make which date, as long as at least %{count} have answered. If everybody answered the same, this shows what each person chose.",
        count: Open.min_public_answers()
      )
    ]
  end

  defp responsible(project) do
    officer =
      project.dpo_appointed &&
        dgettext("events", "Data protection officer: %{contact}.", contact: contact(project))

    controller = Privacy.controller_line(project)

    Enum.filter([if(controller == "", do: missing(), else: controller), officer], & &1)
  end

  defp basis(project, emails?) do
    required =
      dgettext(
        "polls",
        "Taking part is voluntary. To take part, we need a name or initials and your answers for the dates, so that we can assign the answers and find the date. Without these details we cannot count your answer."
      )

    optional = emails? && dgettext("polls", "Giving an email address is optional.")

    [
      purpose(project),
      dgettext("polls", "On request we explain how we weighed our interests against yours."),
      Enum.filter([required, optional], & &1) |> Enum.join(" ")
    ]
  end

  defp recipients(settings, project) do
    [
      dgettext(
        "polls",
        "The individual answers are open to the people at %{organisation} who are allowed to see this poll. For the technical operation and for sending emails we use service providers (hosting, email delivery). Your details are not used for newsletters or later invitations.",
        organisation: organisation(project)
      )
      | counts(settings)
    ]
  end

  defp email_address do
    [
      dgettext(
        "polls",
        "We send you a message in which you confirm your address."
      ) <>
        " " <>
        dngettext(
          "polls",
          "Without the confirmation we delete the address after about %{count} hour.",
          "Without the confirmation we delete the address after about %{count} hours.",
          Open.unconfirmed_address_hours()
        ),
      dgettext(
        "polls",
        "So that nobody can trigger messages with the addresses of others, we count the messages per address. For this we keep a value derived from the address for about 24 hours, from which alone the address cannot be read (legitimate interest, Art. 6(1)(f) GDPR)."
      )
    ]
  end

  defp misuse do
    dgettext(
      "polls",
      "To keep out automated or abusive entries, we process technical connection data. For this we briefly form a protected identifier from your IP address. It serves only to limit abusive requests and is deleted after about 24 hours. Our legitimate interest is the secure and reliable operation of the poll."
    )
  end

  defp retention(poll, settings, emails?) do
    answer =
      case settings.retention_days do
        0 ->
          dgettext(
            "polls",
            "The poll ends when the date is fixed, or at the latest on %{date}. We delete your answer shortly after that.",
            date: end_text(poll)
          )

        days ->
          dngettext(
            "polls",
            "The poll ends when the date is fixed, or at the latest on %{date}. We delete your answer about %{count} day after that.",
            "The poll ends when the date is fixed, or at the latest on %{date}. We delete your answer about %{count} days after that.",
            days,
            date: end_text(poll)
          )
      end

    Enum.filter([answer, emails? && address_retention(settings)], & &1)
  end

  defp address_retention(settings) do
    case Open.address_days(settings) do
      0 ->
        dgettext(
          "polls",
          "We delete your email address earlier, as soon as the messages you asked for are done, and shortly after the end of the poll at the latest."
        )

      days ->
        dngettext(
          "polls",
          "We delete your email address earlier, as soon as the messages you asked for are done, and about %{count} day after the end of the poll at the latest.",
          "We delete your email address earlier, as soon as the messages you asked for are done, and about %{count} days after the end of the poll at the latest.",
          days
        )
    end
  end

  defp backups do
    dngettext(
      "polls",
      "Deleted details can remain in protected backups for at most %{count} day. They are not used in the ordinary way during that time. When a backup is restored, earlier deletions are taken into account again.",
      "Deleted details can remain in protected backups for at most %{count} days. They are not used in the ordinary way during that time. When a backup is restored, earlier deletions are taken into account again.",
      Privacy.backup_days()
    )
  end

  defp rights(project) do
    [
      dgettext(
        "polls",
        "Where the legal requirements are met, you have the right of access, rectification, erasure, restriction of processing and data portability."
      ),
      dgettext(
        "polls",
        "You can delete your answer at any time with your personal link. For everything else, write to %{contact}.",
        contact: contact(project)
      ),
      dgettext("polls", "There is no automated decision-making, including profiling.")
    ]
  end

  defp complaint(project) do
    dgettext(
      "polls",
      "You can complain to a data protection supervisory authority, in particular in the Member State where you live, where you work or where you believe the law was broken. One you can turn to is %{authority}.",
      authority: project.supervisory_authority || missing()
    )
  end

  # The preview of a draft is drawn before all of this has to be there.
  defp organisation(project), do: project.data_controller || missing()

  defp contact(project), do: Keila.Privacy.contact(project) || missing()

  defp end_text(poll),
    do: if(Open.ended_at(poll), do: OpenPollPage.end_text(poll), else: missing())

  defp missing, do: "…"
end
