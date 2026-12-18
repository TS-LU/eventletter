defmodule KeilaWeb.ArchiveControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  alias Keila.Archive
  alias Keila.CampaignGroups
  alias Keila.Events
  alias Keila.Polls
  alias Keila.ProjectSettings

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    sender = insert!(:mailings_sender, project_id: project.id)

    contact =
      insert!(:contact,
        project_id: project.id,
        email: "anna.muster@example.org",
        first_name: "Annabelle",
        last_name: "Musterfrau"
      )

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        subject: "Invitation <%= 1 %> #panic()",
        text_body: "Dear {{ contact.first_name }},\n\nsee you #soon.",
        sent_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Board meeting",
        "description" => "Agenda attached.",
        "starts_at" => ~U[2099-03-02 18:00:00Z],
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in",
        "sender_id" => sender.id
      })

    {:ok, 1} = Events.add_participants(event, [contact.id], :system)

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Next meeting",
        "time_zone" => "Europe/Luxembourg",
        "sender_id" => sender.id,
        "options" => [%{starts_at: ~U[2099-03-02 18:00:00Z], all_day: false, position: 0}]
      })

    {:ok, 1} = Polls.add_participants(poll, [contact.id])

    {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "Fest"})
    {:ok, 1} = CampaignGroups.set_campaigns(group, [campaign.id])
    {:ok, 1} = CampaignGroups.set_events(group, [event.id])
    {:ok, 1} = CampaignGroups.set_polls(group, [poll.id])

    %{
      conn: conn,
      project: project,
      contact: contact,
      campaign: campaign,
      event: event,
      poll: poll,
      group: group
    }
  end

  # A small PDF with the given number of pages.
  defp pages(count) do
    source = "#for i in range(#{count}) { [Page]; if i < #{count - 1} { pagebreak() } }"
    {:ok, pdf} = Typst.render_to_pdf(source, [], system_fonts: false)
    pdf
  end

  defp attachment(name, data, size \\ nil),
    do: %{name: name, caption: name, size: size || byte_size(data), load: fn -> data end}

  # Everything a PDF holds in compressed streams, such as its embedded files.
  defp streams(pdf) do
    ~r/stream\r?\n(.*?)\r?\nendstream/s
    |> Regex.scan(pdf, capture: :all_but_first)
    |> Enum.map(fn [data] ->
      try do
        :zlib.uncompress(data)
      rescue
        ErlangError -> data
      end
    end)
  end

  defp build(kind, item, %{project: project}),
    do: Archive.Documents.build(kind, item, project: project)

  defp everything(document),
    do:
      inspect(Map.take(document, [:meta, :sections, :files]),
        limit: :infinity,
        printable_limit: :infinity
      )

  test "a member downloads each kind as a PDF", context do
    %{conn: conn, project: project} = context

    for {action, item, name} <- [
          {:campaign, context.campaign, "email"},
          {:event, context.event, "event"},
          {:poll, context.poll, "date-poll"},
          {:dossier, context.group, "dossier"}
        ] do
      conn = get(conn, Routes.archive_path(conn, action, project.id, item.id))
      assert <<"%PDF-", _::binary>> = response(conn, 200)
      assert [disposition] = get_resp_header(conn, "content-disposition")
      assert disposition =~ ~s(filename="#{name}_#{item.id}_)
      assert get_resp_header(conn, "cache-control") == ["no-store"]
    end
  end

  test "no document and no file names a recipient or participant", context do
    {:ok, _} =
      Events.add_attachment(
        context.event,
        %{path: tmp_file(pages(1)), filename: "agenda.pdf"},
        :system
      )

    items = [
      {:email, Keila.Mailings.get_project_campaign(context.project.id, context.campaign.id)},
      {:event, context.event},
      {:poll, context.poll},
      {:dossier, context.group}
    ]

    for {kind, item} <- items do
      document = build(kind, item, context)
      assert {:ok, pdf} = Archive.pdf(document)
      embedded = streams(pdf)

      # The original of the email is really among the embedded files.
      for file <- document.files, do: assert(file.data in embedded)

      text = everything(document) <> pdf <> Enum.join(embedded)

      for value <- ["anna.muster", "Annabelle", "Musterfrau", "admin@"] do
        refute text =~ value, "#{kind} names #{value}"
      end
    end
  end

  defp tmp_file(data) do
    path = Path.join(System.tmp_dir!(), "archive-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, data)
    on_exit(fn -> File.rm(path) end)
    path
  end

  test "an orphaned reply stays out of the dated history", context do
    [person] = Events.get_event_participants(context.event)
    Events.audit(context.event, person, :system, "reply_changed", "pending", "accepted")
    Keila.Repo.delete!(person)
    document = build(:event, context.event, context)
    refute everything(document) =~ "reply_changed"
    assert everything(document) =~ "Changes of single replies, not listed: 1"
  end

  test "an email shows its text as written, not as code", context do
    campaign = Keila.Mailings.get_project_campaign(context.project.id, context.campaign.id)
    document = build(:email, campaign, context)

    assert document.title == "Invitation <%= 1 %> #panic()"
    assert everything(document) =~ "see you #soon."
    assert everything(document) =~ "Dear [First name],"
    assert {:ok, <<"%PDF-", _::binary>> = pdf} = Archive.pdf(document)
    # Typst falls back silently when a font is missing.
    assert pdf =~ "IBMPlexSans"

    assert {:ok, <<"%PDF-", _::binary>>} = Archive.pdf(%{document | lang: "pt_BR"})
  end

  test "the invitation shows no link of a sample recipient", context do
    for {kind, item} <- [event: context.event, poll: context.poll] do
      text = context |> then(&build(kind, item, &1)) |> everything()
      refute text =~ "/preview/", "#{kind} keeps the sample link"
      assert text =~ "[personal link]"
    end
  end

  test "a chosen whole day keeps the date in the poll time zone", context do
    {:ok, _} = ProjectSettings.update(context.project.id, %{"time_zone" => "Etc/UTC"})
    [option] = Keila.Repo.preload(context.poll, :options).options

    Keila.Repo.update!(
      Ecto.Changeset.change(option, all_day: true, starts_at: ~U[2099-03-01 23:00:00Z])
    )

    poll = Keila.Repo.update!(Ecto.Changeset.change(context.poll, chosen_option_id: option.id))
    document = build(:poll, Keila.Repo.reload!(poll), context)
    assert ["Fixed date", "2099-03-02"] in document.meta
  end

  test "attached PDF files are embedded and shown page by page", context do
    two = pages(2)
    assert Archive.page_count(two) == {:ok, 2}
    assert Archive.page_count("%PDF-1.4 broken") == :error
    assert Archive.page_count(binary_part(two, 0, 200)) == :error

    document = build(:event, context.event, context)

    attachments = [
      attachment("agenda.pdf", two),
      attachment("broken.pdf", "%PDF-1.4 broken")
    ]

    assert {:ok, pdf} = Archive.pdf(%{document | attachments: attachments})
    assert two in streams(pdf)
  end

  test "too many pages or too large files make no PDF", context do
    document = build(:event, context.event, context)

    many = attachment("many.pdf", pages(Archive.max_attachment_pages() + 1))
    assert Archive.pdf(%{document | attachments: [many]}) == {:error, :too_many_pages}

    # Too large files are not even read.
    large = %{
      name: "large.pdf",
      caption: "large.pdf",
      size: Archive.max_attachment_bytes() + 1,
      load: fn -> flunk("the file was read") end
    }

    assert Archive.pdf(%{document | attachments: [large]}) == {:error, :attachments_too_large}
  end

  test "items of other projects are not found", %{conn: conn, project: project} do
    {_conn, other} = with_login_and_project(build_conn(), user: insert!(:user))
    campaign = insert!(:mailings_campaign, project_id: other.id)
    path = Routes.archive_path(conn, :campaign, project.id, campaign.id)

    assert_error_sent 404, fn -> get(conn, path) end
  end

  test "a project with exports off has none", %{conn: conn, project: project, poll: poll} do
    {:ok, _} = ProjectSettings.update(project.id, %{"export_level" => "off"})

    path = Routes.archive_path(conn, :poll, project.id, poll.id)
    assert_error_sent 404, fn -> get(conn, path) end

    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    refute body =~ ~s(data-test="archive-download")
  end

  test "the pages offer the PDF", %{conn: conn, project: project} = context do
    for path <- [
          Routes.poll_path(conn, :show, project.id, context.poll.id),
          Routes.event_path(conn, :show, project.id, context.event.id),
          Routes.campaign_path(conn, :stats, project.id, context.campaign.id)
        ] do
      assert conn |> get(path) |> html_response(200) =~ ~s(data-test="archive-download")
    end
  end
end
