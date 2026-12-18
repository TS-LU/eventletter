defmodule KeilaWeb.EventMessageController do
  @moduledoc """
  Messages to a group of participants (ADR 0009, step 2): write a draft,
  check it with the number of recipients, a preview and a test email, then
  send it.
  """
  use KeilaWeb, :controller

  alias Keila.Events
  alias Keila.Events.{EmailPreview, EventMessage, EventMessages}
  alias KeilaWeb.EventView

  plug :fetch_event
  plug :fetch_message when action not in [:new, :create]

  def new(conn, params) do
    group = Enum.find(EventMessage.groups(), :accepted, &(to_string(&1) == params["group"]))
    render_form(conn, EventMessages.change_message(%EventMessage{group: group}), :new)
  end

  def create(conn, params) do
    event = conn.assigns.event
    message_params = params["message"] || %{}

    case EventMessages.create_message(event, message_params, upload(params)) do
      {:ok, message} ->
        redirect(conn, to: show_path(conn, message))

      {:error, %Ecto.Changeset{} = changeset} ->
        render_form(conn, %{changeset | action: :insert}, :new)

      {:error, reason} ->
        changeset = EventMessages.change_message(%EventMessage{}, message_params)

        conn
        |> put_flash(:error, file_error(reason))
        |> render_form(changeset, :new)
    end
  end

  def show(conn, _params) do
    %{event: event, message: message} = conn.assigns

    conn
    |> assign(:check, EventMessages.check(event, message))
    |> assign(:files, EventMessages.files(message))
    |> assign(:preview, EmailPreview.render(event, {:message, message}))
    |> put_meta(:title, message.subject)
    |> render("show.html")
  end

  def edit(conn, _params) do
    message = conn.assigns.message

    if message.state == :draft do
      render_form(conn, EventMessages.change_message(message), :edit)
    else
      redirect(conn, to: show_path(conn, message))
    end
  end

  def update(conn, params) do
    message = conn.assigns.message
    message_params = params["message"] || %{}
    remove_file? = params["remove_file"] == "true"

    case EventMessages.update_message(message, message_params, upload(params), remove_file?) do
      {:ok, message} ->
        redirect(conn, to: show_path(conn, message))

      {:error, %Ecto.Changeset{} = changeset} ->
        render_form(conn, changeset, :edit)

      {:error, reason} ->
        conn
        |> put_flash(:error, file_error(reason))
        |> redirect(to: show_path(conn, message))
    end
  end

  def delete(conn, _params) do
    event = conn.assigns.event

    case EventMessages.delete_message(conn.assigns.message) do
      :ok ->
        conn
        |> put_flash(:info, dgettext("eventletter", "The draft was deleted."))
        |> redirect(to: Routes.event_path(conn, :show, event.project_id, event.id))

      {:error, reason} ->
        conn
        |> put_flash(:error, file_error(reason))
        |> redirect(to: show_path(conn, conn.assigns.message))
    end
  end

  def test(conn, _params) do
    %{event: event, message: message} = conn.assigns
    email = conn.assigns.current_user.email

    case EmailPreview.send_test(event, {:message, message}, email) do
      :ok ->
        put_flash(
          conn,
          :info,
          dgettext("eventletter", "A test email is being sent to %{email}.", email: email)
        )

      {:error, reason} ->
        put_flash(conn, :error, EventView.error_message(reason))
    end
    |> redirect(to: show_path(conn, message))
  end

  def send_message(conn, params) do
    %{event: event, message: message} = conn.assigns
    actor = {:user, conn.assigns.current_user.id}

    case EventMessages.send_message(event, message, actor, params["confirm_warnings"] == "true") do
      {:ok, count} ->
        conn
        |> put_flash(
          :info,
          dngettext(
            "eventletter",
            "The message is being sent to %{count} person.",
            "The message is being sent to %{count} people.",
            count
          )
        )
        |> redirect(to: Routes.event_path(conn, :show, event.project_id, event.id))

      {:error, :check_failed} ->
        conn
        |> put_flash(
          :error,
          dgettext("eventletter", "Please go through the check before sending.")
        )
        |> redirect(to: show_path(conn, message))

      {:error, reason} ->
        conn
        |> put_flash(:error, file_error(reason))
        |> redirect(to: show_path(conn, message))
    end
  end

  defp render_form(conn, changeset, mode) do
    conn
    |> assign(:changeset, changeset)
    |> assign(:mode, mode)
    |> assign(:group_counts, EventMessages.group_counts(conn.assigns.event))
    |> assign(:files, if(mode == :edit, do: EventMessages.files(conn.assigns.message), else: []))
    |> put_meta(:title, dgettext("eventletter", "Message to participants"))
    |> render("form.html")
  end

  # No uploads in the demo instance (ADR 0021)
  defp upload(%{"file" => %Plug.Upload{} = upload}) do
    if not Keila.Demo.enabled?(), do: %{path: upload.path, filename: upload.filename}
  end

  defp upload(_params), do: nil

  defp file_error(:not_a_pdf), do: dgettext("eventletter", "Only PDF files can be attached.")

  defp file_error(:too_large),
    do: dgettext("eventletter", "The file is larger than 10 MB.")

  defp file_error(:message_sent),
    do: dgettext("eventletter", "This message was already sent.")

  defp file_error(reason), do: EventView.error_message(reason)

  defp show_path(conn, message) do
    event = conn.assigns.event
    Routes.event_message_path(conn, :show, event.project_id, event.id, message.id)
  end

  defp fetch_event(conn, _opts) do
    case Events.get_project_event(conn.assigns.current_project.id, conn.path_params["id"]) do
      nil -> raise KeilaWeb.NotFoundError
      event -> assign(conn, :event, event)
    end
  end

  defp fetch_message(conn, _opts) do
    case EventMessages.get_message(conn.assigns.event, conn.path_params["message_id"]) do
      nil -> raise KeilaWeb.NotFoundError
      message -> assign(conn, :message, message)
    end
  end
end
