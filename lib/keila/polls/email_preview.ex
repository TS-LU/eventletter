defmodule Keila.Polls.EmailPreview do
  @moduledoc """
  Preview, test email and send check of date poll emails (ADR 0011, step 3),
  like `Keila.Events.EmailPreview` and `Keila.Events.SendCheck` for events.

  Preview and test email use the real email for a sample participant: the
  first invited contact, or an invented contact when nobody is invited yet.
  The sample never carries a real participant id, so the answer link in a
  preview or test email does not work. Neither function changes participants
  or creates outbox rows.
  """

  use Keila.Repo

  alias Keila.Contacts.Contact
  alias Keila.Events.{EmailMessage, Emails}
  alias Keila.Mailings.TransactionalMessage
  alias Keila.Polls
  alias Keila.Polls.{Mailer, Participant, Poll}

  @kinds [:invitation, :reminder]
  @sample_id "preview"

  @doc "Email kinds that can be previewed."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc "Parses a kind from a request parameter, defaulting to `:invitation`."
  @spec parse_kind(String.t() | nil) :: atom()
  def parse_kind(value), do: Enum.find(@kinds, :invitation, &(to_string(&1) == value))

  @doc "Renders the email of `kind` for the sample participant."
  @spec render(Poll.t(), atom()) ::
          {:ok, %{subject: String.t(), html_body: String.t(), recipient: String.t()}}
          | {:error, term()}
  def render(%Poll{} = poll, kind) when kind in @kinds do
    with :ok <- check_sender(poll) do
      participant = sample_participant(poll)
      {params, _content} = message_params(poll, kind, participant)

      params =
        params
        |> Map.delete("contact_id")
        |> Map.merge(%{
          "recipient_email" => participant.contact.email,
          "recipient_name" => recipient_name(participant.contact)
        })

      case TransactionalMessage.preview(poll.project_id, params) do
        {:ok, %{valid?: true} = output} ->
          {:ok,
           %{
             subject: output.subject,
             html_body:
               String.replace(output.html_body, EmailMessage.unsubscribe_placeholder(), "#"),
             recipient: recipient_name(participant.contact)
           }}

        {:ok, output} ->
          {:error, {:rendering_failed, output.errors}}

        error ->
          error
      end
    end
  end

  @doc """
  Subject and texts of the email of `kind` as written for `contact`, for the
  archive (ADR 0026). No participant is looked up, and nothing is sent. The
  HTML has the layout of the poll when a sender is chosen.
  """
  @spec content(Poll.t(), atom(), Contact.t()) :: map()
  def content(%Poll{} = poll, kind, %Contact{} = contact) when kind in @kinds do
    participant = %Participant{
      id: @sample_id,
      poll_id: poll.id,
      project_id: poll.project_id,
      link_version: 0,
      contact: contact
    }

    {params, content} = message_params(poll, kind, participant)

    params =
      params
      |> Map.delete("contact_id")
      |> Map.merge(%{
        "recipient_email" => contact.email,
        "recipient_name" => recipient_name(contact)
      })

    html =
      with :ok <- check_sender(poll),
           {:ok, %{valid?: true} = output} <-
             TransactionalMessage.preview(poll.project_id, params) do
        String.replace(output.html_body, EmailMessage.unsubscribe_placeholder(), "#")
      else
        _ -> content.html_body
      end

    %{subject: content.subject, text_body: content.text_body, html_body: html}
  end

  @doc """
  Sends the email of `kind` for the sample participant to `email` only,
  through the poll's sender, with "[Test]" in front of the subject.
  """
  @spec send_test(Poll.t(), atom(), String.t()) :: :ok | {:error, term()}
  def send_test(%Poll{} = poll, kind, email) when kind in @kinds and is_binary(email) do
    with :ok <- check_sender(poll) do
      participant = sample_participant(poll)
      {params, content} = message_params(poll, kind, participant)

      params =
        params
        |> Map.delete("contact_id")
        |> Map.put("recipient_email", email)
        |> update_in(["assigns", "subject"], &Keila.Events.Emails.short_label("[Test] " <> &1))

      result =
        Repo.transact(fn ->
          with {:ok, message} <- TransactionalMessage.deliver(poll.project_id, params) do
            message
            |> Ecto.Changeset.change(
              text_body: content.text_body,
              html_body:
                String.replace(message.html_body, EmailMessage.unsubscribe_placeholder(), "#")
            )
            |> Repo.update!()

            {:ok, :ok}
          end
        end)

      case result do
        {:ok, :ok} -> :ok
        error -> error
      end
    end
  end

  @doc """
  The check shown before the invitations go out: problems that prevent
  sending, notes worth a look, and the number of recipients.
  """
  @spec send_check(Poll.t(), DateTime.t()) :: %{
          recipients: non_neg_integer(),
          inactive: non_neg_integer(),
          problems: [atom()],
          notes: [atom()]
        }
  def send_check(%Poll{} = poll, now \\ DateTime.utc_now()) do
    poll = Repo.preload(poll, :options)
    participants = Polls.get_poll_participants(poll)
    recipients = length(Mailer.uninvited(poll))

    inactive =
      Enum.count(participants, fn p ->
        p.contact && p.contact.status != :active && is_nil(p.invited_at)
      end)

    problems =
      [
        poll.options == [] && :no_options,
        is_nil(poll.sender_id) && :no_sender,
        poll.state not in [:draft, :open] && :poll_closed,
        poll.closes_at && DateTime.compare(poll.closes_at, now) != :gt && :closes_in_past,
        recipients == 0 && :no_recipients
      ]
      |> Enum.filter(& &1)

    notes =
      [
        is_nil(poll.closes_at) && :no_closing_time,
        Enum.any?(
          poll.options,
          &(&1.starts_at && DateTime.compare(&1.starts_at, now) == :lt)
        ) && :dates_in_past,
        inactive > 0 && :inactive_skipped
      ]
      |> Enum.filter(& &1)

    %{recipients: recipients, inactive: inactive, problems: problems, notes: notes}
  end

  @doc "Sample participant: the first invited contact, or an invented contact."
  @spec sample_participant(Poll.t()) :: Participant.t()
  def sample_participant(%Poll{} = poll) do
    contact =
      Repo.one(
        from(p in Participant,
          join: c in assoc(p, :contact),
          where: p.poll_id == ^poll.id,
          order_by: [asc: p.inserted_at, asc: p.id],
          limit: 1,
          select: c
        )
      ) ||
        %Contact{first_name: "Alex", last_name: "Example", email: "alex@example.org"}

    %Participant{
      id: @sample_id,
      poll_id: poll.id,
      project_id: poll.project_id,
      link_version: 0,
      contact: contact
    }
  end

  defp message_params(poll, kind, participant) do
    poll = Repo.preload(poll, :options)
    template = EmailMessage.template(poll)
    colors = if template, do: Emails.template_colors(template.assigns), else: %{}

    content =
      kind
      |> Keila.Polls.Emails.build(poll, participant, colors)
      |> Emails.with_closing(poll.project_id, template)

    {EmailMessage.content_params(poll, template, nil, content), content}
  end

  defp check_sender(%Poll{sender_id: nil}), do: {:error, :no_sender}
  defp check_sender(_poll), do: :ok

  defp recipient_name(%Contact{} = contact) do
    [contact.first_name, contact.last_name]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" ")
    |> case do
      "" -> contact.email
      name -> name
    end
  end
end
