defmodule Keila.SetupTest do
  use Keila.DataCase, async: false
  alias Keila.{Auth, Mailings, Projects, Roles, Setup}

  @input %{"email" => "owner@example.org", "project_name" => "Sample Club"}
  @sender %{
    "from_email" => "news@example.org",
    "smtp_relay" => "mail.internal",
    "smtp_port" => 2525,
    "smtp_tls_mode" => "none",
    "smtp_username" => "instance-1",
    "smtp_password" => "not-a-real-password"
  }
  @with_sender Map.put(@input, "sender", @sender)

  setup do
    %{root: insert!(:group)}
  end

  test "a migrated database without seed data returns a JSON error", %{root: root} do
    Repo.delete!(root)
    assert {1, output} = Setup.answer(Jason.encode!(@input))
    assert Jason.decode!(output) == %{"status" => "error", "reason" => "not_initialised"}
    assert Repo.aggregate(Projects.Project, :count) == 0
  end

  test "creates the first project with its responsible member and a password link" do
    assert {:ok, result} = Setup.first_project(@input)
    assert result.created

    user = Auth.find_user_by_email("owner@example.org")
    assert user.activated_at
    assert Keila.Accounts.get_user_account(user.id)

    assert [project] = Projects.get_user_projects(user.id)
    assert project.id == result.project_id
    assert project.name == "Sample Club"
    assert Roles.role(project.id, user.id) == :responsible

    assert "/auth/reset/" <> key = URI.parse(result.password_link).path
    assert Auth.find_token(key, "auth.reset").user_id == user.id
  end

  test "sends no email" do
    assert {:ok, _} = Setup.first_project(@input)

    refute_received {:email, _}
    assert Repo.aggregate(Oban.Job, :count) == 0
  end

  test "repeating the same input changes nothing" do
    {:ok, first} = Setup.first_project(@input)
    user = Auth.find_user_by_email("owner@example.org")

    assert {:ok, again} =
             Setup.first_project(%{@input | "email" => " Owner@Example.org "})

    refute again.created
    assert again.project_id == first.project_id
    assert Auth.find_user_by_email("owner@example.org").password_hash == user.password_hash
    assert Repo.aggregate(Projects.Project, :count) == 1
  end

  test "refuses when another project already exists" do
    {:ok, _} = Setup.first_project(@input)

    for other <- [
          %{@input | "email" => "second@example.org"},
          %{@input | "project_name" => "Another Club"}
        ] do
      assert Setup.first_project(other) == {:error, :already_set_up}
    end

    assert Repo.aggregate(Projects.Project, :count) == 1
    refute Auth.find_user_by_email("second@example.org")
  end

  test "keeps the password of an account that exists already" do
    user = insert!(:activated_user, email: "owner@example.org")

    assert {:ok, result} = Setup.first_project(@input)
    assert result.user_id == user.id
    assert Auth.find_user_by_email("owner@example.org").password_hash == user.password_hash

    # The project belongs to the account, also when the account was missing.
    account = Keila.Accounts.get_user_account(user.id)
    [project] = Projects.get_user_projects(user.id)
    assert Repo.get!(Auth.Group, project.group_id).parent_id == account.group_id
  end

  test "activates an account that was never confirmed" do
    insert!(:user, email: "owner@example.org")

    assert {:ok, _} = Setup.first_project(@input)
    assert Auth.find_user_by_email("owner@example.org").activated_at
  end

  test "rejects incomplete or unexpected input and creates nothing" do
    for input <- [
          %{},
          %{"email" => "owner@example.org"},
          %{@input | "email" => "not-an-address"},
          %{@input | "project_name" => "   "},
          %{@input | "email" => 42},
          Map.put(@input, "password", "do-not-accept-this"),
          []
        ] do
      assert Setup.first_project(input) == {:error, :invalid_input}
    end

    assert Repo.aggregate(Auth.User, :count) == 0
    assert Repo.aggregate(Projects.Project, :count) == 0
  end

  describe "with a sender" do
    test "campaigns of the new project can be sent through the given mail server" do
      assert {:ok, result} = Setup.first_project(@with_sender)
      assert result.sender_created

      assert [sender] = Mailings.get_project_senders(result.project_id)
      assert sender.id == result.sender_id
      assert sender.from_email == "news@example.org"
      assert sender.from_name == "Sample Club"
      assert sender.name == "Sample Club"

      config = Mailings.SenderAdapters.SMTP.to_swoosh_config(sender)
      assert config[:relay] == "mail.internal"
      assert config[:port] == 2525
      assert config[:username] == "instance-1"
      assert config[:password] == "not-a-real-password"
      assert config[:auth] == :always
      assert config[:tls] == :never
    end

    test "takes a sender name and a reply address" do
      sender =
        Map.merge(@sender, %{"from_name" => "The Board", "reply_to_email" => "board@example.org"})

      assert {:ok, result} = Setup.first_project(%{@with_sender | "sender" => sender})

      assert [%{from_name: "The Board", reply_to_email: "board@example.org"}] =
               Mailings.get_project_senders(result.project_id)
    end

    test "repeating the input keeps the sender as it is" do
      {:ok, first} = Setup.first_project(@with_sender)

      changed = %{@sender | "smtp_password" => "another-password"}
      assert {:ok, again} = Setup.first_project(%{@with_sender | "sender" => changed})

      refute again.sender_created
      assert again.sender_id == first.sender_id
      assert [sender] = Mailings.get_project_senders(first.project_id)
      assert sender.config.smtp_password == "not-a-real-password"
    end

    test "refuses a second sender" do
      {:ok, _} = Setup.first_project(@with_sender)

      other = %{@sender | "from_email" => "other@example.org"}

      assert Setup.first_project(%{@with_sender | "sender" => other}) ==
               {:error, :already_set_up}

      assert Repo.aggregate(Mailings.Sender, :count) == 1
    end

    test "adds the sender to a project that was set up without one" do
      {:ok, first} = Setup.first_project(@input)
      refute Map.has_key?(first, :sender_id)

      assert {:ok, again} = Setup.first_project(@with_sender)
      refute again.created
      assert again.sender_created
      assert [_] = Mailings.get_project_senders(first.project_id)
    end

    test "rejects an incomplete sender and creates nothing" do
      for sender <- [
            %{},
            Map.delete(@sender, "smtp_password"),
            %{@sender | "from_email" => "not-an-address"},
            %{@sender | "smtp_port" => "2525"},
            %{@sender | "smtp_port" => 0},
            %{@sender | "smtp_tls_mode" => "perhaps"},
            %{@sender | "smtp_relay" => "  "},
            Map.put(@sender, "shared_sender_id", "1"),
            "news@example.org",
            nil
          ] do
        assert Setup.first_project(%{@with_sender | "sender" => sender}) ==
                 {:error, :invalid_input},
               "accepted #{inspect(sender)}"
      end

      assert Repo.aggregate(Auth.User, :count) == 0
      assert Repo.aggregate(Projects.Project, :count) == 0
      assert Repo.aggregate(Mailings.Sender, :count) == 0
    end

    test "never prints the mail password" do
      assert {0, output} = Setup.answer(Jason.encode!(@with_sender))
      refute output =~ "not-a-real-password"
    end
  end

  test "answers one line of JSON" do
    assert {0, output} = Setup.answer(Jason.encode!(@input))

    assert %{"status" => "ok", "created" => true, "password_link" => _} = Jason.decode!(output)
    refute output =~ "\n"

    assert {1, output} = Setup.answer("{not json")
    assert Jason.decode!(output) == %{"status" => "error", "reason" => "invalid_input"}

    assert {1, output} = Setup.answer(Jason.encode!(%{@input | "email" => "x@example.org"}))
    assert Jason.decode!(output) == %{"status" => "error", "reason" => "already_set_up"}
  end
end
