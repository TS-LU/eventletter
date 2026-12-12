defmodule Keila.Events.EmailClosingTest do
  use Keila.DataCase

  alias Keila.Events.Emails
  alias Keila.ProjectSettings

  @content %Emails.Content{
    subject: "Invitation",
    html_body: "<html></html>",
    html_content: "<div>Hello</div>",
    html_slots: %{},
    text_body: "Hello\n"
  }

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  test "adds the signature and the footer of the project", %{project: project} do
    {:ok, _} =
      ProjectSettings.update(project.id, %{
        "signature" => "Best regards,\nthe <committee>",
        "footer_text" => "You are a member."
      })

    content = Emails.with_closing(@content, project.id, nil)

    assert content.html_body =~ "Best regards,<br>the &lt;committee&gt;"
    assert content.html_body =~ "You are a member."

    assert content.text_body ==
             "Hello\n\nBest regards,\nthe <committee>\n\n-- \nYou are a member.\n"
  end

  test "changes nothing without texts or with a template", %{project: project} do
    assert Emails.with_closing(@content, project.id, nil) == @content

    {:ok, _} = ProjectSettings.update(project.id, %{"signature" => "Best regards"})

    assert Emails.with_closing(@content, project.id, %Keila.Templates.Template{}) == @content
  end
end
