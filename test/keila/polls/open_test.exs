defmodule Keila.Polls.OpenTest do
  # Not async: some tests change the application environment.
  use Keila.DataCase, async: false
  import Keila.OpenPollsTestHelper

  alias Keila.{Polls, Privacy, Trash}
  alias Keila.Polls.{Open, OpenResponse, OpenSettings, OpenVote, Poll}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    open_polls_ready!(project)
    %{project: project, user: user}
  end

  defp errors(changeset), do: Keyword.keys(changeset.errors)
  defp dates(poll), do: for(o <- poll.options, do: %{"id" => o.id, "starts_at" => o.starts_at})
  defp responses, do: Repo.aggregate(OpenResponse, :count)

  describe "making a poll open" do
    test "only a draft date poll without invited people", %{project: project} do
      poll = date_poll!(project)
      assert {:ok, %OpenSettings{} = settings} = Open.make_open(poll)
      assert {:ok, %{id: id}} = Open.make_open(poll)
      assert id == settings.id
      assert byte_size(Base.url_decode64!(settings.public_key, padding: false)) == 16

      assert {:error, :open_poll} =
               Polls.add_participants(poll, [insert!(:contact, project_id: project.id).id])

      invited = date_poll!(project)
      {:ok, 1} = Polls.add_participants(invited, [insert!(:contact, project_id: project.id).id])
      assert {:error, :has_participants} = Open.make_open(invited)

      {:ok, vote} = Polls.create_poll(project.id, %{"kind" => "vote", "title" => "New flag"})
      assert {:error, :not_a_date_poll} = Open.make_open(vote)

      {:ok, running} = project |> date_poll!() |> Polls.open_poll()
      assert {:error, :invalid_state} = Open.make_open(running)
    end

    test "never anonymous, with names or with remarks", %{project: project} do
      for field <- ["anonymous", "show_names", "allow_remarks"] do
        poll = date_poll!(project, %{field => true})
        assert {:error, changeset} = Open.make_open(poll)
        assert errors(changeset) == [String.to_existing_atom(field)]
        refute Open.settings(poll)

        poll = date_poll!(project)
        {:ok, _} = Open.make_open(poll)
        assert {:error, changeset} = Polls.update_poll(poll, %{field => true})
        assert errors(changeset) == [String.to_existing_atom(field)]
      end
    end

    test "ends at the last date unless an earlier end is set", %{project: project} do
      last = in_days(12)

      for {closes_at, expected} <- [
            {nil, last},
            {in_days(20), last},
            {in_days(3), in_days(3)}
          ] do
        poll = date_poll!(project, %{"closes_at" => closes_at})
        {:ok, _} = Open.make_open(poll)
        assert Polls.get_poll(poll.id).closes_at == expected
      end
    end

    test "can be taken back while it is a draft", %{project: project} do
      poll = date_poll!(project)
      {:ok, _} = Open.make_open(poll)
      assert :ok = Open.make_invited(poll)
      refute Open.settings(poll)

      assert {:error, :invalid_state} = Open.make_invited(open_poll!(project))
    end

    test "polls with invited people are not affected", %{project: project} do
      poll = date_poll!(project, %{"closes_at" => in_days(20), "show_names" => true})
      {:ok, 1} = Polls.add_participants(poll, [insert!(:contact, project_id: project.id).id])
      assert {:ok, poll} = Polls.open_poll(poll)
      assert {:ok, poll} = Polls.update_poll(poll, %{"closes_at" => nil})
      refute Open.open?(poll)
      assert {:error, :not_an_open_poll} = Open.respond(poll, %{"name" => "A. B."})
      assert {:error, :not_an_open_poll} = Open.update_settings(poll, %{})
    end
  end

  describe "locks" do
    test "a complete open poll takes answers", %{project: project} do
      poll = open_poll!(project)
      assert Open.missing(poll) == []
      assert Open.open?(poll)
      assert %OpenResponse{} = respond!(poll)
    end

    test "each missing field of the project, before and after opening", %{project: project} do
      fields = [
        data_controller: %{"data_controller" => ""},
        data_controller_address: %{"data_controller_address" => ""},
        data_controller_email: %{"data_controller_email" => ""},
        supervisory_authority: %{"supervisory_authority" => ""},
        privacy_url: %{"privacy_url" => ""},
        dpo_contact: %{"dpo_appointed" => true, "dpo_contact" => ""},
        special_purpose: %{"organisation_purposes" => ["political"]}
      ]

      running = open_poll!(project)
      response = respond!(running)
      draft = date_poll!(project)
      {:ok, _} = Open.make_open(draft)
      {:ok, _} = Open.answer_sensitive_question(draft, :no, nil)

      for {name, params} <- fields do
        before = Keila.ProjectSettings.get_or_new(project.id)

        # An appointed officer without contact cannot be saved in the form
        {:ok, _} =
          with {:error, _} <- Privacy.save(project.id, params, nil) do
            before
            |> Ecto.Changeset.change(dpo_appointed: true, dpo_contact: nil)
            |> Repo.update()
          end

        assert Open.missing(running) == [name]
        refute Open.open?(running)
        assert {:error, :not_ready} = Polls.open_poll(draft)
        assert {:error, :not_ready} = Open.respond(running, %{"name" => "A. B."})
        assert {:error, :not_ready} = Open.change_response(response, %{"name" => "C. D."})

        # People still see their answer
        assert Open.get_response(running, response.id)

        Repo.delete_all(Keila.ProjectSettings.Settings)
        open_polls_ready!(project)
        assert Open.missing(running) == []
      end

      Privacy.save(project.id, %{"privacy_url" => ""}, nil)
      assert :ok = Open.delete_response(running, response.id)
    end

    test "the question about sensitive data must be answered with no", %{
      project: project,
      user: user
    } do
      poll = date_poll!(project)
      {:ok, _} = Open.make_open(poll)
      assert Open.missing(poll) == [:sensitive_question]
      assert {:error, :not_ready} = Polls.open_poll(poll)

      for answer <- [:yes, :unsure] do
        {:ok, _} = Open.answer_sensitive_question(poll, answer, user.id)
        assert Open.missing(poll) == [:sensitive]
        assert {:error, :not_ready} = Polls.open_poll(poll)
      end

      assert {:error, :invalid_answer} = Open.answer_sensitive_question(poll, :maybe, user.id)

      {:ok, settings} = Open.answer_sensitive_question(poll, :no, user.id)
      assert settings.sensitive_answered_by_id == user.id
      assert %DateTime{} = settings.sensitive_answered_at
      assert {:ok, _} = Polls.open_poll(poll)
    end

    test "a running poll is saved only with a new answer when it changes", %{
      project: project,
      user: user
    } do
      poll = open_poll!(project)

      for change <- [
            fn _ -> %{"title" => "Next long hike"} end,
            fn _ -> %{"description" => "Bring water."} end,
            fn _ -> %{"location" => "Station"} end,
            fn _ -> %{"online_meeting_url" => "https://meet.example.org/hike"} end,
            fn poll -> %{"options" => dates(poll) ++ [%{"starts_at" => in_days(13)}]} end,
            fn poll -> %{"options" => tl(dates(poll))} end
          ] do
        assert {:error, changeset} = Polls.update_poll(poll, change.(poll))
        assert [sensitive_answer: {_, [validation: :ask_again]}] = changeset.errors
        assert Polls.get_poll(poll.id) == poll
        assert Open.open?(poll)

        changes = %{sensitive_answer: :no, user_id: user.id}
        fresh = open_poll!(project)
        assert {:ok, fresh} = Polls.update_poll(fresh, change.(fresh), changes)
        assert Open.open?(fresh)
        assert Open.settings(fresh).sensitive_answered_by_id == user.id
      end

      # Without a change that matters nothing is asked
      assert {:ok, _} =
               Polls.update_poll(poll, %{"title" => poll.title, "reminders_enabled" => false})

      # With another answer it is saved, but takes no more answers
      changes = %{sensitive_answer: :unsure, user_id: user.id}
      assert {:ok, poll} = Polls.update_poll(poll, %{"title" => "Clinic visit"}, changes)
      assert Open.missing(poll) == [:sensitive]
    end

    test "a draft that changes has to be answered again before it opens", %{project: project} do
      draft = date_poll!(project)
      {:ok, _} = Open.make_open(draft)
      {:ok, _} = Open.answer_sensitive_question(draft, :no, nil)

      assert {:ok, draft} = Polls.update_poll(draft, %{"location" => "Station"})
      assert Open.missing(draft) == [:sensitive_question]
      settings = Open.settings(draft)
      assert is_nil(settings.sensitive_answered_at)
      assert is_nil(settings.sensitive_answered_by_id)
    end

    test "invalid settings and the poll are saved together or not at all", %{project: project} do
      poll = open_poll!(project)

      assert {:error, changeset} =
               Polls.update_poll(poll, %{"closes_at" => in_days(4)}, %{
                 settings: %{"retention_days" => "91"}
               })

      assert errors(changeset) == [:open_settings]
      assert Polls.get_poll(poll.id).closes_at == poll.closes_at

      assert {:error, _} =
               Polls.update_poll(poll, %{"closes_at" => in_days(13)}, %{
                 settings: %{"retention_days" => "5"}
               })

      assert Open.settings(poll).retention_days == 30
    end

    test "a demo takes no answers", %{project: project} do
      poll = open_poll!(project)
      System.put_env("DEMO_MODE", "true")
      on_exit(fn -> System.delete_env("DEMO_MODE") end)

      assert Open.missing(poll) == [:demo]
      assert {:error, :not_ready} = Open.respond(poll, %{"name" => "A. B."})
    end

    test "answers of another poll that are kept too long", %{project: project} do
      poll = open_poll!(project)
      late = open_poll!(project)
      respond!(late)
      now = DateTime.utc_now(:second)

      set_end!(late, DateTime.add(now, -31 * 86_400 + 1, :second))
      assert Open.missing(poll, now) == []

      set_end!(late, DateTime.add(now, -31 * 86_400, :second))
      assert Open.missing(poll, now) == [:deletion_overdue]
      assert Open.overdue_count(now) == 1
      assert {:error, :not_ready} = Open.respond(poll, %{"name" => "A. B."})

      :ok = Open.purge(now)
      assert Open.missing(poll, now) == []
    end

    test "switched off, only reading and deleting work", %{project: project} do
      poll = open_poll!(project)
      response = respond!(poll)
      draft = date_poll!(project)
      {:ok, _} = Open.make_open(draft)
      {:ok, _} = Open.answer_sensitive_question(draft, :no, nil)

      Application.put_env(:keila, Open, enabled: false)
      on_exit(fn -> Application.put_env(:keila, Open, enabled: true) end)

      refute Open.open?(poll)
      assert {:error, :disabled} = Open.make_open(date_poll!(project))
      assert {:error, :disabled} = Polls.open_poll(draft)
      assert {:error, :disabled} = Open.respond(poll, %{"name" => "A. B."})
      assert {:error, :disabled} = Open.change_response(response, %{"name" => "C. D."})
      assert Open.get_response(poll, response.id)
      assert :ok = Open.delete_response(poll, response.id)
    end

    test "the configuration of a release has them switched on, with the privacy notice" do
      config = Config.Reader.read!("config/config.exs", env: :prod, target: :host)
      assert config[:keila][Open] == [enabled: true]
      assert config[:keila][KeilaWeb.OpenPollNotice] == [texts: KeilaWeb.OpenPollNotice.Texts]
    end
  end

  describe "the end" do
    test "is at the latest the last date", %{project: project} do
      poll = open_poll!(project)

      # Without a time it is the last date
      assert {:ok, poll} = Polls.update_poll(poll, %{"closes_at" => nil})
      assert poll.closes_at == in_days(12)
      assert {:error, changeset} = Polls.update_poll(poll, %{"closes_at" => in_days(13)})
      assert errors(changeset) == [:closes_at]

      # Without the last date the end would be too late
      options = for o <- Enum.take(poll.options, 2), do: %{"id" => o.id}

      assert {:error, changeset} =
               Polls.update_poll(poll, %{"options" => options}, %{sensitive_answer: :no})

      assert errors(changeset) == [:closes_at]
    end

    test "a running poll keeps at least one date", %{project: project} do
      poll = open_poll!(project)
      assert {:error, changeset} = Polls.update_poll(poll, %{"options" => []})
      assert :options in errors(changeset)

      # Also when the dates are gone for another reason
      Repo.delete_all(from(o in Polls.Option, where: o.poll_id == ^poll.id))
      poll = Polls.get_poll(poll.id)
      assert Open.missing(poll) == [:no_dates]
      refute Open.open?(poll)
      assert {:error, :not_ready} = Open.respond(poll, %{"name" => "A. B."})
    end

    test "cannot be moved into the past, and a draft in the past not be opened", %{
      project: project
    } do
      poll = open_poll!(project)
      past = DateTime.add(DateTime.utc_now(:second), -60, :second)
      assert {:error, changeset} = Polls.update_poll(poll, %{"closes_at" => past})
      assert errors(changeset) == [:closes_at]

      draft = date_poll!(project, %{"closes_at" => past})
      {:ok, _} = Open.make_open(draft)
      {:ok, _} = Open.answer_sensitive_question(draft, :no, nil)
      assert {:error, :invalid_open_poll} = Polls.open_poll(draft)
    end

    test "comes with the closing time although the poll is still open", %{project: project} do
      poll = open_poll!(project)
      response = respond!(poll)

      assert {:error, :poll_closed} =
               Open.respond(poll, %{"name" => "A. B."}, now: poll.closes_at)

      just_before = DateTime.add(poll.closes_at, -1, :second)
      assert {:ok, _} = Open.respond(poll, %{"name" => "A. B."}, now: just_before)

      poll = set_end!(poll, DateTime.add(DateTime.utc_now(:second), -1, :second))
      assert poll.state == :open
      refute Open.open?(poll)
      assert {:error, :poll_closed} = Open.respond(poll, %{"name" => "A. B."})
      assert {:error, :poll_closed} = Open.change_response(response, %{"name" => "C. D."})
      assert {:error, :poll_closed} = Polls.update_poll(poll, %{"title" => "Later"})
    end

    test "comes earlier when the poll is closed, and closing late changes nothing", %{
      project: project
    } do
      poll = open_poll!(project)
      {:ok, closed} = Polls.close_poll(poll)
      assert Open.ended_at(closed) == closed.closed_at
      assert {:error, :poll_closed} = Open.respond(poll, %{"name" => "A. B."})

      ended = DateTime.add(DateTime.utc_now(:second), -3600, :second)
      poll = project |> open_poll!() |> set_end!(ended)
      {:ok, closed} = Polls.close_poll(poll, hd(poll.options).id)
      assert Open.ended_at(closed) == ended
      assert Open.delete_after(closed, Open.settings(closed)) == DateTime.add(ended, 30, :day)
    end

    test "only moves forward after the first answer, also when it was deleted", %{
      project: project
    } do
      poll = open_poll!(project)
      assert {:ok, poll} = Polls.update_poll(poll, %{"closes_at" => in_days(6)})
      response = respond!(poll)
      :ok = Open.delete_response(poll, response.id)

      assert {:error, changeset} = Polls.update_poll(poll, %{"closes_at" => in_days(7)})
      assert errors(changeset) == [:closes_at]
      assert {:ok, _} = Polls.update_poll(poll, %{"closes_at" => in_days(4)})
    end
  end

  describe "settings" do
    test "limits and the reason for a longer time", %{project: project} do
      poll = date_poll!(project)
      {:ok, settings} = Open.make_open(poll)
      assert %{retention_days: 30, max_responses: 100, show_totals: false} = settings

      for params <- [
            %{"retention_days" => -1},
            %{"retention_days" => 91, "retention_reason" => "Annual report"},
            %{"retention_days" => 31},
            %{"retention_days" => 31, "retention_reason" => " "},
            %{"max_responses" => 0},
            %{"max_responses" => 1001}
          ] do
        assert {:error, %Ecto.Changeset{}} = Open.update_settings(poll, params)
      end

      assert {:ok, %{retention_reason: "Annual report"}} =
               Open.update_settings(poll, %{
                 "retention_days" => 90,
                 "retention_reason" => "Annual report"
               })

      assert {:ok, %{retention_days: 0, retention_reason: nil}} =
               Open.update_settings(poll, %{"retention_days" => 0, "max_responses" => 1000})
    end

    test "what people were told only changes in their favour", %{project: project} do
      poll = open_poll!(project, %{}, %{"show_totals" => true})
      respond!(poll)

      assert {:error, changeset} = Open.update_settings(poll, %{"retention_days" => 31})
      assert :retention_days in errors(changeset)
      assert {:ok, _} = Open.update_settings(poll, %{"retention_days" => 7})
      assert {:error, _} = Open.update_settings(poll, %{"retention_days" => 8})

      assert {:ok, _} = Open.update_settings(poll, %{"show_totals" => false})
      assert {:error, changeset} = Open.update_settings(poll, %{"show_totals" => true})
      assert errors(changeset) == [:show_totals]
    end

    test "a new public key replaces the old one", %{project: project} do
      poll = open_poll!(project)
      old = Open.settings(poll).public_key
      {:ok, settings} = Open.renew_public_key(poll)
      assert settings.public_key != old
    end

    test "a copy has the settings, a new key and asks again", %{project: project} do
      poll = open_poll!(project, %{}, %{"retention_days" => 10, "show_totals" => true})
      respond!(poll)
      {:ok, copy} = Polls.copy_poll(poll)

      settings = Open.settings(copy)
      assert %{retention_days: 10, show_totals: true, first_response_at: nil} = settings
      assert settings.public_key != Open.settings(poll).public_key
      assert is_nil(settings.sensitive_answer)
      assert Open.list_responses(copy) == []
    end
  end

  describe "answers" do
    test "every date gets an answer", %{project: project} do
      poll = open_poll!(project)
      [a, b, c] = Enum.map(poll.options, & &1.id)

      {:ok, response} =
        Open.respond(poll, %{
          "name" => "  A. B. ",
          "answers" => %{to_string(a) => "yes", to_string(b) => "maybe", to_string(c) => ""}
        })

      assert response.name == "A. B."
      assert [%{id: id, votes: votes}] = Open.list_responses(poll)
      assert id == response.id
      assert Map.new(votes, &{&1.option_id, &1.answer}) == %{a => :yes, b => :maybe, c => :no}
      assert %DateTime{} = Open.settings(poll).first_response_at
    end

    test "invalid ones are refused", %{project: project} do
      poll = open_poll!(project)
      other = open_poll!(project)
      id = to_string(hd(poll.options).id)

      for answers <- [%{id => "perhaps"}, %{to_string(hd(other.options).id) => "yes"}, "yes"] do
        assert {:error, :invalid_answer} =
                 Open.respond(poll, %{"name" => "A. B.", "answers" => answers})
      end

      combined = String.duplicate("a\u0301", 51)

      for name <- [
            nil,
            " ",
            String.duplicate("a", 101),
            combined,
            "see https://example.org",
            "<b>A</b>",
            "A\0B",
            "A\nB",
            "\u200B",
            "A\u202EB"
          ] do
        assert {:error, %Ecto.Changeset{} = changeset} = Open.respond(poll, %{"name" => name})
        assert errors(changeset) == [:name]
      end

      assert responses() == 0
      assert is_nil(Open.settings(poll).first_response_at)
    end

    test "maybe only when the poll offers it", %{project: project} do
      poll = open_poll!(project, %{"allow_maybe" => false})
      maybe = %{"name" => "A. B.", "answers" => %{to_string(hd(poll.options).id) => "maybe"}}
      assert {:error, :maybe_not_offered} = Open.respond(poll, maybe)
      response = respond!(poll)
      assert {:error, :maybe_not_offered} = Open.change_response(response, maybe)

      # Fixed as soon as somebody has answered
      assert {:error, changeset} = Polls.update_poll(poll, %{"allow_maybe" => true})
      assert errors(changeset) == [:allow_maybe]

      {:ok, copy} = Polls.copy_poll(poll)
      refute copy.allow_maybe
    end

    test "an address needs a purpose and a purpose an address", %{project: project} do
      poll = open_poll!(project)
      name = %{"name" => "A. B."}

      for params <- [
            %{"email" => "ada@example.org"},
            %{"wants_date" => "true"},
            %{"email" => "nobody", "wants_link" => "true"},
            %{"email" => "<ada@example.org>", "wants_link" => "true"},
            %{"email" => ~s("ada"@example.org), "wants_link" => "true"},
            %{"email" => "ada(x)@example.org", "wants_link" => "true"},
            %{"email" => "ada @example.org", "wants_link" => "true"},
            %{"email" => "ada@example.org.", "wants_link" => "true"},
            %{"email" => "a\0b@example.org", "wants_link" => "true"}
          ] do
        assert {:error, changeset} = Open.respond(poll, Map.merge(name, params))
        assert Enum.uniq(errors(changeset)) == [:email]
      end

      response = respond!(poll, "A. B.", %{"email" => " Ada@Example.org", "wants_link" => "true"})
      assert response.email == "ada@example.org"

      changeset =
        OpenResponse.creation_changeset(%{"name" => "Zoe", "email" => "ada@example.org"})

      refute inspect(response) =~ ~r/ada@|A\. B\./
      refute inspect(changeset) =~ ~r/ada@|Zoe/
    end

    test "an address of a contact is not linked", %{project: project} do
      contact = insert!(:contact, project_id: project.id, email: "ada@example.org")
      before = Repo.reload!(contact)
      poll = open_poll!(project)
      respond!(poll, "Someone", %{"email" => "ada@example.org", "wants_date" => "true"})

      assert Repo.reload!(contact) == before
      assert Repo.aggregate(Keila.Contacts.Contact, :count) == 1
      assert Polls.get_poll_participants(poll) == []

      {:ok, poll} = Polls.close_poll(poll, hd(poll.options).id)
      {:ok, event} = Polls.create_event(poll, :system)
      assert Keila.Events.get_event_participants(event) == []
    end

    test "the same form is stored once", %{project: project} do
      poll = open_poll!(project)
      key = OpenResponse.new_link_key()
      assert {:ok, _} = Open.respond(poll, %{"name" => "A. B."}, link_key: key)
      assert {:error, :already_sent} = Open.respond(poll, %{"name" => "A. B."}, link_key: key)
      assert {:error, :invalid_answer} = Open.respond(poll, %{"name" => "A."}, link_key: "short")
      assert responses() == 1
    end

    test "sending the form again says that it is saved, whatever changed", %{project: project} do
      poll = open_poll!(project, %{}, %{"max_responses" => 1})
      other = open_poll!(project)
      name = %{"name" => "A. B."}
      opts = [link_key: OpenResponse.new_link_key(), shown: Open.shown(poll)]
      assert {:ok, _} = Open.respond(poll, name, opts)

      # The maximum is reached
      assert {:error, :already_sent} = Open.respond(poll, name, opts)
      assert {:error, :invalid_answer} = Open.respond(other, name, link_key: opts[:link_key])

      # It is locked
      {:ok, _} = Open.answer_sensitive_question(poll, :unsure, nil)
      assert {:error, :already_sent} = Open.respond(poll, name, opts)
      assert {:error, :not_ready} = Open.respond(poll, name)

      # It has ended, until the answer has to be deleted
      {:ok, _} = Polls.close_poll(poll)
      assert {:error, :already_sent} = Open.respond(poll, name, opts)
      assert {:error, :poll_closed} = Open.respond(poll, name)
      assert {:error, :poll_closed} = Open.respond(poll, name, [now: in_days(31)] ++ opts)
      assert responses() == 1
    end

    test "nothing is stored when the dates changed since the form was shown", %{project: project} do
      poll = open_poll!(project)
      shown = Open.shown(poll)
      assert {:ok, response} = Open.respond(poll, %{"name" => "A. B."}, shown: shown)

      options = for o <- poll.options, do: %{"id" => o.id, "starts_at" => o.starts_at}
      added = %{"options" => options ++ [%{"starts_at" => in_days(13)}]}
      {:ok, _} = Polls.update_poll(poll, added, %{sensitive_answer: :no})

      assert {:error, :options_changed} = Open.respond(poll, %{"name" => "C. D."}, shown: shown)

      assert {:error, :options_changed} =
               Open.change_response(response, %{"name" => "C. D."}, shown: shown)
    end

    test "nothing is stored under other terms than the form showed", %{project: project} do
      changes = [
        fn poll -> Open.update_settings(poll, %{"show_totals" => true}) end,
        fn poll ->
          Open.update_settings(poll, %{"retention_days" => 90, "retention_reason" => "Report"})
        end,
        fn poll -> Polls.update_poll(poll, %{"closes_at" => in_days(8)}) end
      ]

      for change <- changes do
        poll = open_poll!(project)
        shown = Open.shown(poll)
        {:ok, _} = change.(poll)
        name = %{"name" => "A. B."}
        assert {:error, :options_changed} = Open.respond(poll, name, shown: shown)

        shown = poll.id |> Polls.get_poll() |> Open.shown()
        assert {:ok, _} = Open.respond(poll, name, shown: shown)
      end
    end

    test "the time of an answered date is fixed", %{project: project} do
      poll = open_poll!(project)
      respond!(poll)
      [first | rest] = for o <- poll.options, do: %{"id" => o.id, "starts_at" => o.starts_at}
      moved = [%{first | "starts_at" => in_days(9)} | rest]
      assert {:error, %Ecto.Changeset{}} = Polls.update_poll(poll, %{"options" => moved})
    end

    test "can be changed", %{project: project} do
      poll = open_poll!(project)
      [a, b, _c] = Enum.map(poll.options, & &1.id)
      response = respond!(poll)
      other = respond!(poll, "Other")

      assert {:ok, _} =
               Open.change_response(response, %{
                 "name" => "C. D.",
                 "answers" => %{to_string(b) => "yes"}
               })

      changed = Open.get_response(poll, response.id)
      assert changed.name == "C. D."
      assert length(changed.votes) == 3
      assert [%{option_id: ^b}] = Enum.filter(changed.votes, &(&1.answer == :yes))

      assert [%{option_id: ^a}] =
               Enum.filter(Open.get_response(poll, other.id).votes, &(&1.answer == :yes))
    end

    test "belong to their poll", %{project: project} do
      poll = open_poll!(project)
      other = open_poll!(project)
      response = respond!(poll)
      refute Open.get_response(other, response.id)
      assert {:error, :not_found} = Open.delete_response(other, response.id)
      assert {:error, :not_found} = Open.delete_response(poll, "nonsense")
      refute Open.get_response(poll, "nonsense")
    end

    test "stop at the maximum", %{project: project} do
      poll = open_poll!(project, %{}, %{"max_responses" => 2})
      response = respond!(poll)
      respond!(poll)
      assert {:error, :full} = Open.respond(poll, %{"name" => "A. B."})
      assert {:ok, _} = Open.change_response(response, %{"name" => "C. D."})
      :ok = Open.delete_response(poll, response.id)
      assert {:ok, _} = Open.respond(poll, %{"name" => "A. B."})
    end

    test "do not appear in the log", %{project: project} do
      poll = open_poll!(project)
      level = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: level) end)

      log =
        ExUnit.CaptureLog.capture_log([level: :debug], fn ->
          response =
            respond!(poll, "Zenobia", %{"email" => "zenobia@example.org", "wants_link" => "true"})

          {:ok, _} = Open.change_response(response, %{"name" => "Zenobia C."})
          :ok = Open.delete_response(poll, response.id)
        end)

      assert log =~ "deleted"
      refute log =~ ~r/zenobia/i
    end
  end

  describe "deleting answers" do
    test "takes the votes along and hides the counts only after the end", %{project: project} do
      poll = open_poll!(project)
      [first, second, _third] = for _ <- 1..3, do: respond!(poll)

      :ok = Open.delete_response(poll, first.id)
      assert Repo.aggregate(OpenVote, :count) == 6
      assert is_nil(Open.settings(poll).totals_hidden_at)

      # The person can delete the answer after the end, too
      poll = set_end!(poll, DateTime.add(DateTime.utc_now(:second), -60, :second))
      :ok = Open.delete_response(poll, second.id)
      assert %DateTime{} = Open.settings(poll).totals_hidden_at
    end

    test "all at once, only of this poll", %{project: project} do
      poll = open_poll!(project)
      other = open_poll!(project)
      for poll <- [poll, poll, other], do: respond!(poll)

      assert {:ok, 2} = Open.delete_all_responses(poll)
      assert {:ok, 0} = Open.delete_all_responses(poll)
      assert is_nil(Open.settings(poll).totals_hidden_at)
      assert responses() == 1
    end
  end

  describe "trash" do
    test "a draft comes back open, without a deleted user", %{project: project} do
      user = insert!(:user)
      poll = date_poll!(project)
      {:ok, _} = Open.make_open(poll)
      {:ok, settings} = Open.answer_sensitive_question(poll, :no, user.id)
      :ok = Polls.delete_poll(poll)
      refute Repo.exists?(OpenSettings)
      Repo.delete!(user)

      [entry] = Trash.list(project.id).data
      assert {:ok, _} = Trash.restore(project.id, entry.id)

      restored = Open.settings(poll)
      assert restored.public_key == settings.public_key
      assert restored.sensitive_answer == :no
      assert is_nil(restored.sensitive_answered_by_id)
    end

    test "answers are deleted at once and do not come back", %{project: project} do
      poll = open_poll!(project)
      for _ <- 1..2, do: respond!(poll)
      assert {:error, :invalid_state} = Polls.delete_poll(poll)
      assert responses() == 2

      {:ok, closed} = Polls.close_poll(poll)
      :ok = Polls.delete_poll(closed)
      assert responses() == 0

      [entry] = Trash.list(project.id).data
      snapshot = Repo.get!(Trash.Entry, entry.id).snapshot

      refute Enum.any?(
               snapshot["tables"],
               &(&1["table"] in ~w(poll_open_responses poll_open_votes))
             )

      assert {:ok, _} = Trash.restore(project.id, entry.id)
      assert Polls.get_poll(poll.id).state == :closed
      assert %DateTime{} = Open.settings(poll).totals_hidden_at
      assert Open.list_responses(poll) == []
    end

    test "an entry from before the update comes back", %{project: project} do
      poll = date_poll!(project)
      :ok = Polls.delete_poll(poll)
      [entry] = Trash.list(project.id).data
      entry = Repo.get!(Trash.Entry, entry.id)
      tables = Enum.reject(entry.snapshot["tables"], &(&1["table"] == "poll_open_settings"))
      entry |> Ecto.Changeset.change(snapshot: %{"tables" => tables}) |> Repo.update!()

      assert {:ok, _} = Trash.restore(project.id, entry.id)
      assert %Poll{} = Polls.get_poll(poll.id)
      refute Open.settings(poll)
    end
  end
end
