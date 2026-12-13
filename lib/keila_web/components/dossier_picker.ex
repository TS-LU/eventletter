defmodule KeilaWeb.DossierPicker do
  @moduledoc """
  The choice of dossiers in the forms of emails, events and date polls: the
  dossiers of the project as check boxes and a field for a new one. The fields
  are read by `Keila.CampaignGroups.file_item/4`.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend
  import KeilaWeb.IconHelper, only: [render_icon: 1]

  alias Keila.CampaignGroups

  attr :project_id, :string, required: true
  attr :kind, :atom, required: true, values: [:campaign, :event, :poll]
  attr :item_id, :any, default: nil
  attr :params, :map, default: nil, doc: "the fields as sent, to show them again after an error"
  attr :groups, :list, default: nil, doc: "preloaded dossiers, for LiveViews"
  attr :selected, :list, default: nil, doc: "preloaded choice, for LiveViews"

  # From this number on the list scrolls instead of growing.
  @scroll_from 8

  def fields(assigns) do
    assigns =
      assigns
      |> assign(:groups, assigns.groups || CampaignGroups.list_groups(assigns.project_id))
      |> assign(:selected, assigns.selected || selected(assigns))
      |> assign(:scroll_from, @scroll_from)
      |> assign(:new_name, (assigns.params || %{})["new"])

    ~H"""
    <fieldset class="form-row dossier-picker">
      <legend class="mb-1">{dgettext("eventletter", "Dossiers (optional)")}</legend>
      <input type="hidden" name="dossiers[present]" value="true" />
      <div
        :if={@groups != []}
        class={[
          "flex flex-wrap gap-x-6",
          length(@groups) >= @scroll_from && "max-h-56 overflow-y-auto"
        ]}
      >
        <label :for={group <- @groups} class="flex items-center gap-2 min-h-[2.75rem] min-w-0">
          <input
            type="checkbox"
            name="dossiers[ids][]"
            value={group.id}
            checked={group.id in @selected}
          />
          <span class="break-words min-w-0">{group.name}</span>
        </label>
      </div>
      <details open={@new_name not in [nil, ""]}>
        <summary class="inline-flex items-center gap-2 min-h-[2.75rem] cursor-pointer underline">
          <span class="flex h-4 w-4" aria-hidden="true">{render_icon(:plus_sm)}</span>
          {dgettext("eventletter", "New dossier")}
        </summary>
        <input
          type="text"
          id={"dossier-new-#{@kind}-#{length(@groups)}"}
          name="dossiers[new]"
          value={@new_name}
          maxlength="80"
          autocomplete="off"
          aria-label={dgettext("eventletter", "Name of the new dossier")}
          placeholder={dgettext("eventletter", "Name of the new dossier")}
          class="text-black w-full min-w-0"
        />
      </details>
    </fieldset>
    """
  end

  defp selected(%{params: %{"present" => _} = params}), do: List.wrap(params["ids"])
  defp selected(%{item_id: nil}), do: []
  defp selected(%{kind: kind, item_id: id}), do: CampaignGroups.group_ids_of(kind, id)

  @doc """
  Stores the choice of a submitted form for the item and tells when the new
  dossier could not be created.
  """
  @spec save(Plug.Conn.t(), CampaignGroups.kind(), struct()) :: Plug.Conn.t()
  def save(conn, kind, item) do
    params = conn.params["dossiers"]

    case CampaignGroups.file_item(item.project_id, kind, item.id, params) do
      :ok -> conn
      {:error, _} -> Phoenix.Controller.put_flash(conn, :error, error_message(params["new"]))
    end
  end

  @doc "The message for a new dossier that could not be created."
  @spec error_message(String.t()) :: String.t()
  def error_message(name) do
    dgettext(
      "eventletter",
      "The new dossier \"%{name}\" could not be created. A name has at most 80 characters.",
      name: String.slice(name, 0, 40) <> if(String.length(name) > 40, do: "…", else: "")
    )
  end
end
