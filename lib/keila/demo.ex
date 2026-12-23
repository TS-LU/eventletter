defmodule Keila.Demo do
  @moduledoc """
  Switch and rules of the public demo instance (ADR 0021).

  With `DEMO_MODE=true` the instance is a demo: no email leaves it, pages that
  change accounts, senders, keys or the project, or that hand out or take in
  files and lists of people, are locked, and a banner says when the data is
  reset. The demo login is a normal user, not an administrator.

  Settings (environment variables):

  - `DEMO_MODE`: `true` or `1` turns the demo on. Anything else is off.
  - `DEMO_RESET_HOURS`: how often the data is reset, default `3`. Only used to
    show the time of the next reset; the reset itself is done by the script
    in `deploy/demo/`.
  - `DEMO_LOGIN_EMAIL` and `DEMO_LOGIN_PASSWORD`: the public demo login that
    the banner shows on the sign-in page.
  """

  use Gettext, backend: KeilaWeb.Gettext.Backend
  require Logger

  @doc "Whether the instance runs as a demo."
  @spec enabled?() :: boolean()
  def enabled?, do: System.get_env("DEMO_MODE") in ["true", "1"]

  @doc """
  Replaces the delivery of an email. The email is dropped and only a line
  without any content is logged.
  """
  @spec discard(Swoosh.Email.t()) :: {:ok, map()}
  def discard(%Swoosh.Email{}) do
    Logger.debug("Demo: an email was not delivered")
    {:ok, %{id: "demo-" <> Base.url_encode64(:crypto.strong_rand_bytes(6), padding: false)}}
  end

  @doc """
  Largest upload in bytes that a LiveView accepts. In the demo it is 1 byte,
  so every real file is refused; the plug cannot see uploads that go over the
  socket.
  """
  @spec max_upload_size(pos_integer()) :: pos_integer()
  def max_upload_size(default), do: if(enabled?(), do: 1, else: default)

  @doc """
  For LiveViews with sending: in the demo the events `send`, `schedule` and
  `send-preview` (test email) are stopped with a message. Otherwise the socket
  is returned unchanged.
  """
  @spec lock_live_sending(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def lock_live_sending(socket) do
    if enabled?() do
      Phoenix.LiveView.attach_hook(socket, :demo_lock, :handle_event, fn
        event, _params, socket when event in ["send", "schedule", "send-preview"] ->
          message = dgettext("eventletter", "No emails are sent in the demo.")

          socket = Phoenix.LiveView.put_flash(socket, :error, message)

          # The flash is shown by the layout, so the page is loaded again.
          case socket.assigns do
            %{campaign: %{id: id, project_id: project_id}} ->
              {:halt,
               Phoenix.LiveView.push_navigate(socket,
                 to:
                   KeilaWeb.Router.Helpers.campaign_path(KeilaWeb.Endpoint, :edit, project_id, id)
               )}

            _ ->
              {:halt, socket}
          end

        _event, _params, socket ->
          {:cont, socket}
      end)
    else
      socket
    end
  end

  @doc "Hours between two resets."
  @spec reset_hours() :: pos_integer()
  def reset_hours do
    case Integer.parse(System.get_env("DEMO_RESET_HOURS", "3")) do
      {hours, ""} when hours in 1..24 -> hours
      _ -> 3
    end
  end

  @doc """
  Time of the next reset. Resets happen at full hours of UTC that can be
  divided by `reset_hours/0`.
  """
  @spec next_reset(DateTime.t()) :: DateTime.t()
  def next_reset(now \\ DateTime.utc_now()) do
    midnight = DateTime.new!(DateTime.to_date(now), ~T[00:00:00], "Etc/UTC")
    passed = div(DateTime.diff(now, midnight), 3600)
    hours = reset_hours()
    DateTime.add(midnight, min((div(passed, hours) + 1) * hours, 24) * 3600)
  end

  @doc "The public demo login as `{email, password}` or `nil`."
  @spec login() :: {String.t(), String.t()} | nil
  def login do
    with email when email not in [nil, ""] <- System.get_env("DEMO_LOGIN_EMAIL"),
         password when password not in [nil, ""] <- System.get_env("DEMO_LOGIN_PASSWORD") do
      {email, password}
    else
      _ -> nil
    end
  end

  @doc """
  Whether `email` is the public demo login. Its password is shown to everyone,
  so the brake for wrong passwords does not lock this account: any visitor
  could otherwise keep all others out.
  """
  @spec public_login?(String.t()) :: boolean()
  def public_login?(email) do
    case enabled?() && login() do
      {login, _password} -> normalize(email) == normalize(login)
      _ -> false
    end
  end

  defp normalize(email), do: email |> String.trim() |> String.downcase()

  # Pages locked for every method. Forms of LiveViews are saved over the
  # socket, so their page is locked, not only the save.
  @locked_pages [
    ~r{^/admin(/|$)},
    ~r{^/projects/new$},
    ~r{^/projects/[^/]+/delete$},
    ~r{^/projects/[^/]+/senders/(new|[^/]+/edit|[^/]+/delete)$},
    ~r{^/projects/[^/]+/api_keys(/|$)},
    ~r{^/projects/[^/]+/contacts/import$},
    # Exports of lists of people and of whole projects
    ~r{^/projects/[^/]+/(contacts/export|export\.zip)$},
    ~r{^/projects/[^/]+/segments/[^/]+/contacts_export$},
    ~r{^/projects/[^/]+/(events|polls)/[^/]+/export$}
  ]

  # Pages that may be read but not changed.
  @locked_changes [
    ~r{^/account(/|$)},
    ~r{^/projects/[^/]+/(edit|theme|senders|settings/members)(/|$)},
    # Uploads of files
    ~r{^/projects/.*/(attachments|files)(/|$)},
    # Everything that sends: invitations, updates, reminders, messages, test
    # emails and resending. Previews stay open.
    ~r{^/projects/[^/]+/(events|polls|campaigns)/[^/]+/(send|updates|remind|resend)$},
    ~r{^/projects/[^/]+/events/[^/]+/messages/[^/]+/(send|test)$},
    ~r{^/projects/[^/]+/events/[^/]+/email-preview/test$},
    # A cancelled event and a fixed date are announced by email
    ~r{^/projects/[^/]+/events/[^/]+/cancel$},
    ~r{^/projects/[^/]+/polls/[^/]+/fix$},
    # The link and the answers of an open date poll
    ~r{^/projects/[^/]+/polls/[^/]+/(public_link|open_answers)(/|$)},
    ~r{^/projects/[^/]+/polls/[^/]+/preview/test$}
  ]

  @doc """
  Whether a request is locked in the demo. `path_info` is the list of path
  segments of the request.
  """
  @spec locked?(String.t(), [String.t()]) :: boolean()
  def locked?(method, path_info) do
    # The router decodes the segments before it matches a route, so the rules
    # look at the decoded path as well.
    path = "/" <> Enum.map_join(path_info, "/", &URI.decode/1)

    Enum.any?(@locked_pages, &Regex.match?(&1, path)) or
      (method not in ["GET", "HEAD"] and Enum.any?(@locked_changes, &Regex.match?(&1, path)))
  end
end
