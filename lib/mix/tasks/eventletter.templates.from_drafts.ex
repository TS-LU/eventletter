defmodule Mix.Tasks.Eventletter.Templates.FromDrafts do
  @shortdoc "Turns draft campaigns into campaign templates (ADR 0010)"
  @moduledoc """
  Turns unsent draft campaigns of a project into campaign templates.

      mix eventletter.templates.from_drafts --project ID [--prefix PREFIX] [--apply] [--delete]

  Without `--apply`, the drafts are only listed (dry run). `--prefix` limits
  the drafts to subjects starting with it and removes it from name and
  subject. `--delete` deletes each draft after its template was created.

  In the Docker image, use `bin/keila rpc` with
  `Keila.ContentTemplates.FromDrafts.cli/1` instead, see
  docs/content-templates.md.
  """
  use Mix.Task

  @impl true
  def run(args) do
    Mix.Task.run("app.start")

    case Keila.ContentTemplates.FromDrafts.cli(args) do
      :ok -> :ok
      {:error, reason} -> Mix.raise("Stopped: #{inspect(reason)}")
    end
  end
end
