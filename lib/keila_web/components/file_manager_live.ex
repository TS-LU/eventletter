defmodule KeilaWeb.FileManagerLiveComponent do
  use Phoenix.LiveComponent

  @impl true
  def mount(socket) do
    {:ok,
     socket
     # Eventletter: no uploads in the demo instance (ADR 0021)
     |> allow_upload(:files,
       accept: ~w(.jpg .jpeg .png .gif .webp),
       max_file_size: Keila.Demo.max_upload_size(8_000_000)
     )
     |> assign(:files, [])
     |> assign(:page, 0)}
  end

  @impl true
  @spec update(any, any) :: none
  def update(assigns, socket) do
    {:ok,
     socket
     |> assign(assigns)
     # Eventletter: only responsible members delete files (ADR 0028)
     |> then(&assign(&1, :may_delete?, role_allows?(&1, :manage)))
     |> put_files()}
  end

  @impl true
  def render(assigns) do
    Phoenix.View.render(KeilaWeb.ComponentView, "file_manager_live.html", assigns)
  end

  @impl true
  def handle_event("validate-upload", _, socket) do
    {:noreply, socket}
  end

  def handle_event("upload", _, socket) do
    # Eventletter: checked at the moment of the upload (ADR 0028)
    guarded(socket, :edit, &upload/1)
  end

  # The library belongs to the whole project and a file can be part of emails,
  # templates and layouts, so only responsible members delete it (ADR 0028).
  def handle_event("delete_upload", params, socket) do
    guarded(socket, :manage, &delete_upload(params, &1))
  end

  def handle_event("change-page", %{"page" => page}, socket) do
    if signed_in?(socket),
      do: change_page(String.to_integer(page), socket),
      else: sign_in_again(socket)
  end

  defp change_page(page, socket) do
    socket =
      socket
      |> assign(:page, page)
      |> put_files()

    {:noreply, socket}
  end

  defp upload(socket) do
    consume_uploaded_entries(socket, :files, fn %{path: path}, entry ->
      meta = [filename: entry.client_name, type: entry.client_type]

      Keila.Files.store_file(socket.assigns.current_project_id, path, meta)
    end)

    {:noreply, socket |> put_files()}
  end

  defp delete_upload(%{"id" => file_uuid}, socket) do
    project_id = socket.assigns.current_project_id
    campaign_id = socket.assigns[:current_campaign_id]

    case Keila.Files.get_project_file(project_id, file_uuid) do
      nil ->
        {:noreply, socket}

      file ->
        file_url = Keila.Files.get_file_url(file.uuid)

        campaigns =
          Keila.Mailings.search_in_project_campaigns(project_id, file_url)
          |> Enum.filter(fn campaign -> is_nil(campaign_id) or campaign.id != campaign_id end)

        case campaigns do
          [] ->
            case Keila.Files.delete_file(file.uuid) do
              :ok ->
                {:noreply,
                 socket
                 |> push_event("remove_file", %{id: file_uuid, src: file_url})
                 |> put_files()}

              {:error, _} ->
                {:noreply, socket}
            end

          campaigns ->
            campaign_details =
              Enum.map(campaigns, fn campaign ->
                %{
                  id: campaign.id,
                  subject: campaign.subject,
                  status: if(campaign.sent_at, do: "sent", else: "draft")
                }
              end)

            {:noreply,
             push_event(socket, "file_in_use", %{campaigns: campaign_details, id: file_uuid})}
        end
    end
  end

  # Events of a component do not pass the hooks of the page (`KeilaWeb.LiveAuth`),
  # so the browser session is checked here.
  defp guarded(socket, permission, action) do
    cond do
      not signed_in?(socket) -> sign_in_again(socket)
      role_allows?(socket, permission) -> action.(socket)
      true -> {:noreply, socket}
    end
  end

  defp signed_in?(socket), do: KeilaWeb.LiveAuth.allowed?(socket)

  defp sign_in_again(socket),
    do: {:noreply, Phoenix.LiveView.redirect(socket, to: "/auth/login")}

  # From the role as it is now. Nobody who is no member any more.
  defp role_allows?(socket, permission) do
    user_id = socket.assigns[:current_user_id]
    project_id = socket.assigns.current_project_id

    !!(user_id && Keila.Projects.get_user_project(user_id, project_id)) and
      Keila.Roles.allows?(Keila.Roles.role(project_id, user_id), permission)
  end

  # After the last file of a page is deleted, the last page with files is shown.
  defp files_page(project_id, page) do
    case Keila.Files.get_project_files(project_id, paginate: [page_size: 4, page: page]) do
      %{data: [], page_count: pages} when pages > 0 and page > 0 ->
        files_page(project_id, pages - 1)

      files ->
        files
    end
  end

  defp put_files(socket) do
    project_id = socket.assigns.current_project_id

    files = files_page(project_id, socket.assigns.page)

    file_urls =
      files.data
      |> Enum.map(fn file ->
        Keila.Files.get_file_url(file.uuid)
      end)

    socket
    |> assign(:page, files.page)
    |> assign(:files, files)
    |> assign(:file_urls, file_urls)
  end
end
