defmodule KeilaWeb.LiveAuth do
  @moduledoc """
  Keeps a LiveView to the browser session that is signed in (ADR 0028).

  A controller checks the sign-in and the role when it renders a LiveView,
  but what comes over the live connection has to be checked again: the
  signed data in the page stays valid for days. So the controller puts
  `session/1` into the LiveView session, and `on_mount/4` compares it with
  the browser session that connects, when it connects and before every event.
  A LiveView without that entry does not connect.

  After signing out or a change of members, `recheck/1` makes the open pages
  of a user check at once, which covers what goes to a live component and
  therefore not through the hook for events. A page that may stay open keeps
  what has been typed into it.
  """
  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, connected?: 1, redirect: 2]

  alias Keila.Auth
  alias Keila.Roles
  alias KeilaWeb.EventletterPermissions

  @sign_in "/auth/login"

  @doc """
  What the LiveView of this request needs: its user and what the role has to
  include, the same as for the controller action that renders it.
  """
  @spec session(Plug.Conn.t()) :: map()
  def session(conn) do
    project = conn.assigns[:current_project]

    permission =
      if project do
        controller = Phoenix.Controller.controller_module(conn)
        EventletterPermissions.required(controller, Phoenix.Controller.action_name(conn))
      else
        :admin
      end

    %{
      user_id: conn.assigns.current_user.id,
      project_id: project && project.id,
      permission: permission
    }
  end

  @doc "Makes the open LiveViews of a user check their sign-in and role."
  @spec recheck(Auth.User.id()) :: :ok | {:error, term()}
  def recheck(user_id), do: Phoenix.PubSub.broadcast(Keila.PubSub, topic(user_id), __MODULE__)

  @doc "Makes every open LiveView check, for example when maintenance starts."
  def recheck_all(), do: Phoenix.PubSub.broadcast(Keila.PubSub, "live_auth", __MODULE__)

  defp topic(user_id), do: "live_auth:#{user_id}"

  @doc "Whether the browser session of the socket may still use the LiveView."
  @spec allowed?(Phoenix.LiveView.Socket.t()) :: boolean()
  def allowed?(socket),
    do: authorized?(socket.assigns[:live_auth]) and not resting?(socket.assigns[:live_auth])

  # In maintenance only administrators of the instance change anything.
  defp resting?(%{user_id: user_id}),
    do: Keila.Operations.Maintenance.enabled?() and not instance_admin?(user_id)

  defp resting?(_auth), do: false

  defp instance_admin?(user_id),
    do: Auth.has_permission?(user_id, Auth.root_group().id, "administer_keila")

  def on_mount(:default, _params, session, socket) do
    # The first, static rendering is done by a controller that has checked.
    if connected?(socket) do
      # "token" is the one of the connecting browser, never of the page.
      auth = session["auth"] && Map.put(session["auth"], :token, session["token"])

      if authorized?(auth) and not resting?(auth) do
        Phoenix.PubSub.subscribe(Keila.PubSub, topic(auth.user_id))
        Phoenix.PubSub.subscribe(Keila.PubSub, "live_auth")

        {:cont,
         socket
         |> assign(:live_auth, auth)
         |> attach_hook(:live_auth, :handle_event, &check_event/3)
         |> attach_hook(:live_auth, :handle_info, &check_message/2)}
      else
        {:halt, redirect(socket, to: if(authorized?(auth), do: "/", else: @sign_in))}
      end
    else
      {:cont, socket}
    end
  end

  defp check_event(_event, _params, socket) do
    cond do
      allowed?(socket) -> {:cont, socket}
      resting?(socket.assigns[:live_auth]) -> {:halt, redirect(socket, to: "/")}
      true -> {:halt, redirect(socket, to: @sign_in)}
    end
  end

  defp check_message(__MODULE__, socket) do
    cond do
      allowed?(socket) -> {:halt, socket}
      resting?(socket.assigns[:live_auth]) -> {:halt, redirect(socket, to: "/")}
      true -> {:halt, redirect(socket, to: @sign_in)}
    end
  end

  # Eventletter: the editors are components, their events do not pass the hook
  # for events. What they pass on to the page is checked here.
  defp check_message(message, socket)
       when is_tuple(message) and elem(message, 0) in [:email_editor, :email_dialog] do
    if allowed?(socket), do: {:cont, socket}, else: check_event(nil, nil, socket)
  end

  defp check_message(_message, socket), do: {:cont, socket}

  defp authorized?(%{token: token, user_id: user_id} = auth) when is_binary(token) do
    with %Auth.Token{user_id: ^user_id} <- Auth.find_token(token, "web.session"),
         %Auth.User{activated_at: activated_at} when not is_nil(activated_at) <-
           Auth.get_user(user_id) do
      permitted?(auth)
    else
      _ -> false
    end
  end

  defp authorized?(_auth), do: false

  defp permitted?(%{permission: :admin, user_id: user_id}),
    do: Auth.has_permission?(user_id, Auth.root_group().id, "administer_keila")

  # A member without a stored role is responsible, so membership comes first.
  defp permitted?(%{user_id: user_id, project_id: project_id, permission: permission}) do
    Keila.Projects.get_user_project(user_id, project_id) != nil and
      Roles.allows?(Roles.role(project_id, user_id), permission)
  end
end
