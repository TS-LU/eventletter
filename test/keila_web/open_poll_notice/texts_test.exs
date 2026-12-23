defmodule KeilaWeb.OpenPollNotice.TextsTest do
  @moduledoc "The reviewed privacy notice of open polls and the numbers in it."
  # Changes the configuration of the whole instance
  use KeilaWeb.ConnCase, async: false
  import Keila.OpenPollsTestHelper

  alias Keila.{Polls, ProjectSettings}
  alias Keila.Polls.{Open, OpenSettings}
  alias KeilaWeb.OpenPollNotice.Texts

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, %{"name" => "Club"})
    open_polls_ready!(project)

    old = Application.get_env(:keila, KeilaWeb.OpenPollNotice)
    Application.put_env(:keila, KeilaWeb.OpenPollNotice, texts: Texts)
    on_exit(fn -> Application.put_env(:keila, KeilaWeb.OpenPollNotice, old) end)

    %{project: project}
  end

  defp settings(poll, changes \\ %{}), do: Map.merge(Open.settings(poll), changes)

  defp project_settings(project, changes \\ %{}),
    do: Map.merge(ProjectSettings.get_or_new(project.id), changes)

  defp in_locale(locale, fun),
    do: Gettext.with_locale(KeilaWeb.Gettext.Backend, locale, fun)

  defp all_texts(poll, settings, project) do
    Texts.first_level(poll, settings, project) ++
      [Texts.objection(poll, settings, project)] ++
      Enum.flat_map(Texts.second_level(poll, settings, project), fn {heading, paragraphs} ->
        [heading | paragraphs]
      end)
  end

  defp second_level(poll, settings, project),
    do: Map.new(Texts.second_level(poll, settings, project))

  test "the first level is the reviewed German text", %{project: project} do
    poll = open_poll!(project)
    project_settings = project_settings(project)

    in_locale("de", fn ->
      date = KeilaWeb.OpenPollPage.end_text(poll)

      assert Texts.first_level(poll, settings(poll, %{show_totals: true}), project_settings) == [
               "Example Club verarbeitet Ihren Namen oder Ihr Kürzel und Ihre Antworten, um " <>
                 "einen gemeinsamen Termin zu finden (berechtigtes Interesse, Art. 6 Abs. 1 " <>
                 "Buchst. f DSGVO). Die Organisatoren dieser Umfrage sehen Ihre Antwort, andere " <>
                 "Teilnehmende nicht. Ihre E-Mail-Adresse ist freiwillig. Wir verwenden sie nur " <>
                 "für die Mitteilungen, die Sie unten auswählen, nie für Werbung oder spätere " <>
                 "Einladungen, und löschen sie spätestens rund 14 Tage nach dem Ende der " <>
                 "Umfrage. Die Umfrage endet spätestens am #{date}; Ihre Antwort löschen wir " <>
                 "spätestens rund 30 Tage danach. Über Ihren persönlichen Link können Sie Ihre " <>
                 "Antwort bis zum Ende ändern und jederzeit löschen.",
               "Nach dem Ende der Umfrage sehen alle mit dem Link, wie viele Personen an " <>
                 "welchem Termin können, sofern mindestens 5 geantwortet haben. Haben alle " <>
                 "gleich geantwortet, lässt sich daraus erkennen, was jede Person gewählt hat."
             ]

      assert Texts.objection(poll, settings(poll), project_settings) ==
               "Sie können der Verarbeitung aus Gründen, die sich aus Ihrer besonderen " <>
                 "Situation ergeben, jederzeit widersprechen. Schreiben Sie dazu an " <>
                 "privacy@example.org."
    end)
  end

  test "the counts are named only when others see them", %{project: project} do
    poll = open_poll!(project)
    project_settings = project_settings(project)

    assert [_one] =
             Texts.first_level(poll, settings(poll, %{show_totals: false}), project_settings)

    refute Enum.join(all_texts(poll, settings(poll, %{show_totals: false}), project_settings)) =~
             "at least 5"
  end

  test "names the times of this poll", %{project: project} do
    poll = open_poll!(project)
    project_settings = project_settings(project)

    for {days, answer, address} <- [
          {90, "about 90 days", "about 14 days"},
          {7, "about 7 days", "about 7 days"},
          {1, "about 1 day ", "about 1 day "},
          {0, "shortly after that", "shortly after the end of the poll"}
        ] do
      [first | _] =
        Texts.first_level(poll, settings(poll, %{retention_days: days}), project_settings)

      assert first =~ "delete your answer " <> answer
      assert first =~ address

      %{"How long we keep your data" => [kept, earlier]} =
        second_level(poll, settings(poll, %{retention_days: days}), project_settings)

      assert kept =~ if(days == 0, do: "shortly after that", else: answer)
      assert earlier =~ address
    end

    # The same days as the job that deletes uses
    assert Open.address_days(%OpenSettings{retention_days: 90}) == 14
    assert Open.address_days(%OpenSettings{retention_days: 3}) == 3
  end

  test "says nothing about an address when the poll takes none", %{project: project} do
    poll = open_poll!(project, %{"sender_id" => nil})
    refute Open.emails?(poll)

    texts = all_texts(poll, settings(poll), project_settings(project))
    refute Enum.join(texts, " ") =~ "email address"
    refute "Email address" in texts
  end

  test "the second level has every part", %{project: project} do
    poll = open_poll!(project)

    headings =
      in_locale("de", fn ->
        Enum.map(
          Texts.second_level(poll, settings(poll), project_settings(project)),
          &elem(&1, 0)
        )
      end)

    assert headings == [
             "Wer verantwortlich ist",
             "Wozu und auf welcher Grundlage",
             "Wer Ihre Angaben erhält",
             "E-Mail-Adresse",
             "Schutz vor Missbrauch",
             "Wie lange wir Ihre Daten aufbewahren",
             "Sicherungskopien",
             "Ihre Rechte",
             "Ihr Widerspruchsrecht",
             "Beschwerde"
           ]
  end

  test "names the data protection officer as the contact", %{project: project} do
    poll = open_poll!(project)

    officer =
      project_settings(project, %{dpo_appointed: true, dpo_contact: "dpo@example.org"})

    assert Texts.objection(poll, settings(poll), officer) =~ "dpo@example.org"

    assert %{"Who is responsible" => [_, "Data protection officer: dpo@example.org."]} =
             second_level(poll, settings(poll), officer)
  end

  test "the backup time is the one of the instance", %{project: project} do
    poll = open_poll!(project)
    old = Application.get_env(:keila, :backup_keep_days)
    Application.put_env(:keila, :backup_keep_days, 102)

    on_exit(fn ->
      if old,
        do: Application.put_env(:keila, :backup_keep_days, old),
        else: Application.delete_env(:keila, :backup_keep_days)
    end)

    assert %{"Backups" => [text]} = second_level(poll, settings(poll), project_settings(project))
    assert text =~ "at most 102 days"
  end

  test "is translated as a whole", %{project: project} do
    poll = open_poll!(project)
    project_settings = project_settings(project)

    sentences = fn settings ->
      poll
      |> all_texts(settings, project_settings)
      |> Enum.flat_map(&String.split(&1, ~r/(?<=\.) /))
    end

    for days <- [0, 1, 30] do
      settings = settings(poll, %{retention_days: days, show_totals: true})
      english = in_locale("en", fn -> sentences.(settings) end)

      for locale <- ["de", "fr", "lb"] do
        translated = in_locale(locale, fn -> sentences.(settings) end)

        # The first words, since a date inside a sentence changes with the language
        start = fn sentence -> sentence |> String.split() |> Enum.take(4) end
        starts = Enum.map(english, start)

        # The line of the controller is data of the project, not a text
        same = Enum.filter(translated, &(start.(&1) in starts and not (&1 =~ "Example Club,")))
        assert same -- ["1 Main Street, Example Town, privacy@example.org"] == []
      end
    end
  end

  test "the public page shows it, with the link to the privacy policy", %{project: project} do
    poll = open_poll!(project)
    path = "/o/p/" <> Polls.Open.settings(poll).public_key

    html = build_conn() |> get(path) |> html_response(200)
    assert html =~ "Example Club processes your name or initials"
    assert html =~ "Your right to object"
    assert html =~ ~s(href="#{path}/privacy")
    assert html =~ "Privacy notice of this poll"
    refute html =~ "PLACEHOLDER"

    html = build_conn() |> get(path <> "/privacy") |> html_response(200)
    assert html =~ "Protection against misuse"
    assert html =~ ~s(href="https://example.org/privacy")
  end
end
