defmodule Keila.Events.NotificationWorkerTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  import Keila.EventsTestHelper

  alias Keila.Events
  alias Keila.Events.{Notification, NotificationWorker}
  alias Keila.Mailings.Message

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  defp run_all(event_id) do
    from(n in Notification, where: n.event_id == ^event_id and n.state == :pending)
    |> Repo.all()
    |> Enum.each(&perform_job(NotificationWorker, %{"notification_id" => &1.id}))
  end

  test "invitation is handed to Keila with a personal reply link", %{project: project} do
    {event, [p]} = published_event!(project, 1, %{"description" => "Bring {{ secrets }}"})
    run_all(event.id)

    assert %Notification{state: :sent, message_id: message_id} = Repo.one!(Notification)
    message = Repo.get!(Message, message_id)

    assert message.status == :ready
    assert message.contact_id == p.contact_id
    assert message.subject == "Invitation: Monthly meeting"
    assert message.text_body =~ Events.reply_url(p)
    assert message.text_body =~ "Town hall"
    # Organiser text is passed as data, not evaluated as Liquid
    assert message.text_body =~ "Bring {{ secrets }}"
  end

  test "is idempotent", %{project: project} do
    {event, _} = published_event!(project)
    run_all(event.id)
    [n] = Repo.all(Notification)
    assert :ok = perform_job(NotificationWorker, %{"notification_id" => n.id})
    assert 1 == Repo.aggregate(Message, :count)
  end

  test "skips participants who declined before sending", %{project: project} do
    {event, [p]} = published_event!(project)
    {:ok, _} = Events.reply(p, :decline)
    run_all(event.id)

    assert %Notification{state: :skipped, message_id: nil} = Repo.one!(Notification)
    assert 0 == Repo.aggregate(Message, :count)
  end

  test "skips unsubscribed contacts", %{project: project} do
    {event, [p]} = published_event!(project)

    Repo.get!(Keila.Contacts.Contact, p.contact_id)
    |> Ecto.Changeset.change(status: :unsubscribed)
    |> Repo.update!()

    run_all(event.id)
    assert %Notification{state: :skipped} = Repo.one!(Notification)
  end

  test "skips invitations of events cancelled before sending", %{project: project} do
    {event, _} = published_event!(project)
    {:ok, event} = Events.cancel_event(event, :system, notify: false)
    run_all(event.id)

    assert [%Notification{kind: :invitation, state: :skipped}] = Repo.all(Notification)
  end

  test "skips outdated update notifications", %{project: project} do
    {event, _} = published_event!(project)
    run_all(event.id)

    {:ok, event} = Events.update_event(event, %{"location" => "Club house"}, :system)
    {:ok, 1} = Events.send_updates(event, :system)
    {:ok, _event} = Events.update_event(event, %{"location" => "Park"}, :system)
    run_all(event.id)

    assert %Notification{state: :skipped} =
             Repo.one!(from n in Notification, where: n.kind == :update)
  end

  test "cancellation email is sent in the event language", %{project: project} do
    {event, _} = published_event!(project, 1, %{"language" => "de"})
    run_all(event.id)
    {:ok, event} = Events.cancel_event(event, {:user, 1})
    run_all(event.id)

    n = Repo.one!(from n in Notification, where: n.kind == :cancellation)
    assert n.state == :sent
    message = Repo.get!(Message, n.message_id)
    refute message.text_body =~ "/e/"
  end

  test "invitation uses the organiser text, highlights the date and shows the entry code",
       %{project: project} do
    {:ok, starts_at, 0} = DateTime.from_iso8601("2030-11-14T18:30:00Z")

    {event, _} =
      published_event!(project, 1, %{
        "language" => "lb",
        "starts_at" => starts_at,
        "invitation_text" => "Léif Delegéiert,\n\n<b>Dagesuerdnung</b> {{ contact.email }}",
        "access_code" => "8813"
      })

    run_all(event.id)
    message = Repo.get!(Message, Repo.one!(Notification).message_id)

    assert message.subject == "Invitatioun: Monthly meeting"
    # 14.11.2030 is a Thursday; 18:30 UTC is 19:30 in Luxembourg
    assert message.html_body =~ "Donneschdeg, 14.11.2030, 19:30"
    assert message.html_body =~ "Code fir eran: 8813"
    assert message.html_body =~ "&lt;b&gt;Dagesuerdnung&lt;/b&gt; {{ contact.email }}"
    refute message.html_body =~ "Moien"

    assert message.text_body =~ "Léif Delegéiert,\n\n<b>Dagesuerdnung</b> {{ contact.email }}"
    assert message.text_body =~ ">> Donneschdeg, 14.11.2030, 19:30"
    assert message.text_body =~ "Code fir eran: 8813"
  end

  test "cancellations do not repeat the entry code", %{project: project} do
    {event, _} = published_event!(project, 1, %{"access_code" => "4711"})
    run_all(event.id)
    {:ok, event} = Events.cancel_event(event, {:user, 1})
    run_all(event.id)

    n = Repo.one!(from n in Notification, where: n.kind == :cancellation)
    refute Repo.get!(Message, n.message_id).text_body =~ "4711"
  end

  test "with a template, the content goes into its main slot with signatur and unsubscribe link",
       %{project: project} do
    template =
      insert!(:template,
        project_id: project.id,
        type: :html,
        html_body: """
        <html><body>
        <header>Example Club</header>
        <keila-content name="main"></keila-content>
        {% if signatur == "anna" %}<p>Anna Example, President</p>{% endif %}
        {% if signatur == "ben" %}<p>Ben Example, Secretary</p>{% endif %}
        <p>Code: {{ event.access_code }}</p>
        <footer><a href="{{ unsubscribe_link }}">Unsubscribe</a></footer>
        </body></html>
        """
      )

    {:ok, type} =
      Events.create_type(project.id, %{
        "name" => "Council",
        "reply_mode" => "opt_in",
        "template_id" => template.id,
        "signatur" => " Anna "
      })

    {event, [p]} =
      published_event!(project, 1, %{
        "type_id" => type.id,
        "description" => "{{ signatur }}",
        "access_code" => "4711"
      })

    assert event.template_id == template.id
    assert event.signatur == "anna"

    run_all(event.id)
    message = Repo.get!(Message, Repo.one!(Notification).message_id)

    assert message.html_body =~ "<header>Example Club</header>"
    assert message.html_body =~ "Monthly meeting"

    assert message.html_body =~
             Events.reply_url(p) |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

    assert message.html_body =~ "Anna Example, President"
    assert message.html_body =~ "<p>Code: 4711</p>"
    refute message.html_body =~ "Ben Example"
    # Organiser text is still not evaluated as Liquid inside the template
    assert message.html_body =~ "{{ signatur }}"

    unsubscribe = Keila.Mailings.get_unsubscribe_link(project.id, message.id)
    assert message.html_body =~ ~s(href="#{unsubscribe}")
    refute message.html_body =~ "placeholder"
  end

  test "signatur only accepts a short key", %{project: project} do
    assert {:error, changeset} =
             Events.create_type(project.id, %{
               "name" => "Council",
               "reply_mode" => "opt_in",
               "signatur" => "Anna Example"
             })

    assert changeset.errors[:signatur]
  end

  test "the entry code can be left out of the emails", %{project: project} do
    {event, _} =
      published_event!(project, 1, %{"access_code" => "4711", "access_code_in_emails" => false})

    run_all(event.id)
    message = Repo.get!(Message, Repo.one!(Notification).message_id)
    refute message.text_body =~ "4711"
    refute message.html_body =~ "4711"
  end

  test "a template with several slots gets the parts in its slots", %{project: project} do
    template =
      insert!(:template,
        project_id: project.id,
        type: :html,
        html_body: """
        <html><body>
        <section id="main"><keila-content name="main">DEFAULT-MAIN</keila-content></section>
        <section id="infos"><keila-content name="infos">DEFAULT-INFOS</keila-content></section>
        <section id="agenda"><keila-content name="dagesuerdnung">DEFAULT-AGENDA</keila-content></section>
        </body></html>
        """
      )

    {event, [p]} =
      published_event!(project, 1, %{
        "template_id" => template.id,
        "description" => "Item one",
        "access_code" => "4711"
      })

    run_all(event.id)
    html = Repo.get!(Message, Repo.one!(Notification).message_id).html_body

    [_, main] = Regex.run(~r{<section id="main">(.*?)</section>}s, html)
    [_, infos] = Regex.run(~r{<section id="infos">(.*?)</section>}s, html)
    [_, agenda] = Regex.run(~r{<section id="agenda">(.*?)</section>}s, html)

    assert main =~ "You are invited"
    refute main =~ "Monthly meeting"
    assert infos =~ "Monthly meeting"
    assert infos =~ "4711"
    assert agenda =~ "Item one"
    # The template has no slot "schluss", so the reply button goes into main
    assert main =~
             Events.reply_url(p) |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

    refute html =~ "DEFAULT-"
  end
end
