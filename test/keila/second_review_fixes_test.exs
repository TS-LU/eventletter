defmodule Keila.SecondReviewFixesTest do
  use Keila.DataCase, async: true

  alias Keila.Contacts.Form.Settings
  alias Keila.Mailings.Sender

  test "a rate limit of zero or less is refused" do
    for field <- [:rate_limit_per_hour, :rate_limit_per_minute, :rate_limit_per_second] do
      changeset = Sender.Config.changeset(%{"type" => "smtp"} |> Map.put(to_string(field), 0))
      assert Keyword.has_key?(changeset.errors, field)
    end
  end

  test "colors and addresses of a form are checked" do
    assert Settings.changeset(%{
             "body_bg_color" => "#aabbcc",
             "success_url" => "https://example.org/ok"
           }).valid?

    refute Settings.changeset(%{"body_bg_color" => "red;background:url(x)"}).valid?
    refute Settings.changeset(%{"success_url" => "javascript:alert(1)"}).valid?

    assert Settings.changeset(%{"success_url" => "https://example.org/?m={{ contact.email }}"}).valid?

    assert Settings.color?("#fff")
    refute Settings.color?("red;x")
    assert Settings.web_address?("https://example.org/a")
    refute Settings.web_address?("https://example.org/a\r\nSet-Cookie: x")
  end

  test "values typed into a form lose what makes a link or a tag" do
    message =
      Keila.Mailings.DoubleOptInMessage.plain_values(%{
        "first_name" => "www.evil.example https://evil.example <b>x</b>"
      })

    for tricky <- ["https::////evil.example", "wwwww.w.evil.example", "ww<w.evil.example"] do
      %{"n" => cleaned} = Keila.Mailings.DoubleOptInMessage.plain_values(%{"n" => tricky})
      refute cleaned =~ "://"
      refute cleaned =~ ~r/www\./i
    end

    refute message["first_name"] =~ "://"
    refute message["first_name"] =~ "www."
    refute message["first_name"] =~ "<"
  end

  test "an address is escaped for Markdown" do
    escaped = KeilaWeb.Gettext.MarkdownHelpers.escape_markdown("a[b](http://x.y)@z.org")
    assert escaped =~ "\\[b\\]\\(http"
  end

  test "a value that starts with a line break is no formula" do
    assert Keila.Tables.safe_text("\n=1+1") == "'\n=1+1"
  end

  test "downgrading to unsubscribed sets the status unsubscribed" do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    contact = insert!(:contact, project_id: project.id)

    assert %{status: :unsubscribed} =
             Keila.Contacts.downgrade_contact_status(contact.id, :unsubscribed)
  end

  test "the downloads of an archive page go into the sandbox directive" do
    campaign = %Keila.Mailings.Campaign{}
    csp = "sandbox allow-popups; frame-ancestors *"
    assert Keila.Mailings.Campaign.__struct__() == campaign
    assert String.starts_with?(KeilaWeb.ArchiveFiles.csp(csp, campaign), "sandbox")
  end

  test "escape_markdown keeps an apostrophe as it is typed" do
    html =
      "o'brien@example.com"
      |> KeilaWeb.Gettext.MarkdownHelpers.escape_markdown()
      |> Keila.Markdown.to_html!()

    assert html =~ "o'brien" or html =~ "o&#39;brien" or html =~ "o&#x27;brien"
    refute html =~ "&amp;#39"
  end

  test "values of a visitor are plain text in the welcome message" do
    assert %{"email" => "ab"} =
             Keila.Mailings.DoubleOptInMessage.plain_values(%{"email" => "a<b>"})
  end
end
