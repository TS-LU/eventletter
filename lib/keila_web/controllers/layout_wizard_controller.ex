defmodule KeilaWeb.LayoutWizardController do
  @moduledoc """
  Form that creates a new layout without HTML (ADR 0010, part 3).
  """
  use KeilaWeb, :controller
  import Phoenix.LiveView.Controller

  def new(conn, params) do
    project = conn.assigns.current_project

    conn
    |> put_meta(:title, dgettext("eventletter", "New layout without HTML"))
    |> live_render(KeilaWeb.LayoutWizardLive,
      session: %{
        # Eventletter: checked again on the live connection (ADR 0028)
        "auth" => KeilaWeb.LiveAuth.session(conn),
        "current_project" => project,
        "base" => params["from"],
        "locale" => Gettext.get_locale()
      }
    )
  end
end
