defmodule KeilaWeb.PublicRegistrationController do
  @moduledoc """
  The public registration page of an event and the page behind the
  confirmation link (ADR 0031).

  The confirmation needs a click on a button, so mail scanners that open
  links register nobody.
  """
  use KeilaWeb, :controller

  alias Keila.{Events, ProjectSettings}
  alias Keila.Events.{Emails, Registrations}
  alias KeilaWeb.{LoginBrake, PublicLinks}
  require Logger

  plug :put_privacy_headers
  # Only the form sends email; the confirmation needs its own secret link.
  plug :rate_limit when action == :create

  @per_ip_hour 30
  @hour 3_600_000

  def new(conn, %{"event_id" => id}) do
    with_open_event(conn, id, &render_form(&1, &2, %{}, nil))
  end

  # Second stage of the privacy notice (ADR 0032).
  def privacy(conn, %{"event_id" => id}) do
    with_open_event(conn, id, fn conn, event ->
      render(conn, "privacy.html",
        event: event,
        privacy: ProjectSettings.get_or_new(event.project_id),
        hours: Registrations.hours_valid()
      )
    end)
  end

  def create(conn, %{"event_id" => id} = params) do
    registration = if is_map(params["registration"]), do: params["registration"], else: %{}

    with_open_event(conn, id, fn conn, event ->
      # A field that people do not see; programs that fill in everything do.
      if params["website"] in [nil, ""] do
        case Registrations.request(event, registration) do
          :ok -> render(conn, "sent.html", event: event)
          {:error, reason} -> conn |> put_status(422) |> render_form(event, registration, reason)
        end
      else
        render(conn, "sent.html", event: event)
      end
    end)
  end

  def confirm(conn, %{"token" => token}) do
    with %{} = registration <- Registrations.get_by_token(token),
         %{} = event <- Events.get_event(registration.event_id),
         true <- Registrations.open?(event) do
      put_event_locale(event)

      render(conn, "confirm.html", event: event, registration: registration, token: token)
    else
      _ -> render_invalid(conn)
    end
  end

  def post_confirm(conn, %{"token" => token}) do
    registration = Registrations.get_by_token(token)
    event = registration && Events.get_event(registration.event_id)
    if event, do: put_event_locale(event)

    case Registrations.confirm(token) do
      {:ok, participant} ->
        conn
        |> PublicLinks.put_link_session(
          "event_reply:" <> to_string(participant.event_id),
          participant
        )
        |> put_flash(
          :info,
          if(participant.state == :waitlisted,
            do: dgettext("events", "You are on the waiting list."),
            else: dgettext("events", "You are registered.")
          )
        )
        |> redirect(to: Routes.public_event_path(conn, :show, participant.event_id))

      {:error, :full} ->
        conn |> put_status(422) |> render("full.html", event: event)

      {:error, _reason} ->
        render_invalid(conn)
    end
  end

  defp with_open_event(conn, id, fun) do
    with event_id when not is_nil(event_id) <- Keila.PublicAddress.resolve(Events.Event, id),
         %{} = event <- Events.get_event(event_id),
         true <- Registrations.open?(event) do
      put_event_locale(event)
      fun.(conn, event)
    else
      _ -> render_invalid(conn)
    end
  end

  defp render_form(conn, event, values, error) do
    settings = ProjectSettings.get_or_new(event.project_id)

    render(conn, "new.html",
      event: event,
      values: values,
      error: error,
      privacy: settings,
      consent_required?: Keila.Privacy.art9_required?(settings),
      full?: Registrations.full?(event)
    )
  end

  defp render_invalid(conn) do
    conn
    |> put_status(404)
    |> render("invalid.html")
  end

  defp put_event_locale(event) do
    Gettext.put_locale(KeilaWeb.Gettext.Backend, Emails.locale(event))
  end

  defp put_privacy_headers(conn, opts), do: PublicLinks.put_privacy_headers(conn, opts)

  # Per visitor where the address is known (see `KeilaWeb.LoginBrake`), and
  # the limit of all public pages.
  defp rate_limit(conn, _opts) do
    ip = LoginBrake.client_ip(conn)

    if is_nil(ip), do: warn_unknown_address()

    ip_ok? =
      is_nil(ip) or
        match?(
          {:ok, _},
          ExRated.check_rate("event-register:" <> LoginBrake.network(ip), @hour, @per_ip_hour)
        )

    if ip_ok? and PublicLinks.within_limits?(nil) do
      conn
    else
      conn
      |> put_status(429)
      |> render("rate_limited.html")
      |> halt()
    end
  end

  # At most once an hour.
  defp warn_unknown_address do
    if match?({:ok, _}, ExRated.check_rate("event-register-no-ip", @hour, 1)) do
      Logger.warning(
        "Open registration cannot limit per visitor: the address is unknown. Set TRUSTED_PROXIES."
      )
    end
  end
end
