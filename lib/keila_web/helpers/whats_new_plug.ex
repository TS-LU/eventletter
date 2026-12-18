defmodule KeilaWeb.WhatsNewPlug do
  @moduledoc """
  Assigns `:whats_new` when the signed-in user has not seen the notes of
  the current version yet (`Keila.WhatsNew`). The root layout then opens
  the window. The version counts as seen once a page with the window was
  delivered, so a redirect does not use it up.
  """
  import Plug.Conn
  alias Keila.WhatsNew

  def init(opts), do: opts

  def call(%{method: "GET", assigns: %{current_user: %{id: user_id}}} = conn, _opts) do
    case WhatsNew.pending(user_id, Gettext.get_locale()) do
      nil ->
        conn

      entry ->
        conn
        |> assign(:whats_new, entry)
        |> register_before_send(fn
          %{status: 200} = conn ->
            # Standalone print pages do not render the dialog.
            if html?(conn) and Phoenix.Controller.root_layout(conn) != false do
              WhatsNew.mark_seen(user_id, entry.version)
            end

            conn

          conn ->
            conn
        end)
    end
  end

  def call(conn, _opts), do: conn

  defp html?(conn) do
    conn
    |> get_resp_header("content-type")
    |> Enum.any?(&String.starts_with?(&1, "text/html"))
  end
end
