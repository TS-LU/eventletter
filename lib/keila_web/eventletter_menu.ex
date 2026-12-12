defmodule KeilaWeb.EventletterMenu do
  @moduledoc """
  The entries of the project menu in one list: groups with a key, a name, an
  icon and their pages. The side menu is built from this list, so an entry
  is added in one place only.

  Every page has a key, a name (already translated), an icon, a path and the
  rules that make it active. Entries with `visible: false` are left out.
  Sub-pages (`sub`) are shown below their page while that page is open.

  The open group follows from the current path, no JavaScript is needed.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend
  import KeilaWeb.IconHelper, only: [render_icon: 1]
  alias KeilaWeb.Router.Helpers, as: Routes

  @type item :: %{
          key: atom(),
          label: String.t(),
          tile: String.t(),
          icon: atom(),
          path: String.t(),
          exact: boolean(),
          exclude: [String.t()],
          sub: [item()]
        }

  @type group :: %{
          key: atom(),
          label: String.t(),
          short: String.t(),
          icon: atom(),
          items: [item()]
        }

  @doc """
  Groups and pages of the menu of `project`.
  """
  @spec project_groups(Plug.Conn.t(), map()) :: [group()]
  def project_groups(conn, project) do
    id = project.id

    [
      group(:contacts, gettext("Contacts"), :user_group, [
        item(:contacts, gettext("Contacts"), :user_group, Routes.contact_path(conn, :index, id),
          exclude: [Routes.contact_path(conn, :new, id), Routes.contact_path(conn, :import, id)],
          sub: [
            item(
              :contact_new,
              gettext("Create contact"),
              :document_add,
              Routes.contact_path(conn, :new, id),
              exact: true
            ),
            item(
              :contact_import,
              gettext("Import contacts"),
              :user_add,
              Routes.contact_path(conn, :import, id),
              exact: true
            )
          ]
        ),
        item(:segments, gettext("Segments"), :filter, Routes.segment_path(conn, :index, id)),
        item(:forms, gettext("Forms"), :template, Routes.form_path(conn, :index, id),
          exclude: [Routes.form_path(conn, :new, id)],
          sub: [
            item(
              :form_new,
              gettext("Create form"),
              :document_add,
              Routes.form_path(conn, :new, id),
              exact: true
            )
          ]
        )
      ]),
      group(:newsletter, gettext("Newsletter"), :at_symbol, [
        item(:campaigns, gettext("Campaigns"), :at_symbol, Routes.campaign_path(conn, :index, id),
          exclude: [Routes.campaign_path(conn, :new, id)],
          sub: [
            item(
              :campaign_new,
              gettext("Create campaign"),
              :document_add,
              Routes.campaign_path(conn, :new, id),
              exact: true
            )
          ]
        ),
        item(
          :dossiers,
          dgettext("eventletter", "Dossiers"),
          :folder,
          Routes.campaign_group_path(conn, :index, id)
        ),
        item(
          :campaign_stats,
          dgettext("eventletter", "Campaign statistics"),
          :chart_bar,
          Routes.campaign_stats_path(conn, :project, id),
          tile: dgettext("eventletter", "Statistics")
        ),
        item(
          :campaign_templates,
          dgettext("eventletter", "Campaign templates"),
          :bookmark,
          Routes.content_template_path(conn, :index, id),
          tile: dgettext("eventletter", "Templates")
        ),
        item(
          :layouts,
          dgettext("eventletter", "Layouts"),
          :color_swatch,
          Routes.template_path(conn, :index, id),
          exclude: [Routes.template_path(conn, :new, id)],
          sub: [
            item(
              :layout_new,
              dgettext("eventletter", "Create layout"),
              :document_add,
              Routes.template_path(conn, :new, id),
              exact: true
            )
          ]
        )
      ]),
      group(:events, dgettext("eventletter", "Events and polls"), :calendar, [
        item(:events, gettext("Events"), :calendar, Routes.event_path(conn, :index, id),
          exclude: [Routes.event_path(conn, :new, id)],
          sub: [
            item(
              :event_new,
              gettext("Create event"),
              :document_add,
              Routes.event_path(conn, :new, id),
              exact: true
            )
          ]
        ),
        item(
          :polls,
          dgettext("polls", "Date polls"),
          :chart_bar,
          Routes.poll_path(conn, :index, id)
        ),
        item(
          :event_types,
          dgettext("eventletter", "Event types"),
          :template,
          Routes.event_type_path(conn, :index, id),
          tile: dgettext("eventletter", "Types")
        ),
        item(
          :event_templates,
          dgettext("eventletter", "Event templates"),
          :bookmark,
          Routes.event_template_path(conn, :index, id),
          tile: dgettext("eventletter", "Templates")
        )
      ]),
      group(:project, dgettext("eventletter", "Project"), :cog, [
        item(
          :settings,
          gettext("Project settings"),
          :cog,
          Routes.project_settings_path(conn, :index, id),
          tile: dgettext("eventletter", "Settings")
        ),
        item(:senders, gettext("Senders"), :speakerphone, Routes.sender_path(conn, :index, id)),
        item(:theme, gettext("Theme"), :color_swatch, Routes.theme_path(conn, :edit, id),
          exact: true
        ),
        item(:api_keys, gettext("API Keys"), :code, Routes.api_key_path(conn, :index, id),
          exact: true
        ),
        item(
          :trash,
          dgettext("eventletter", "Trash"),
          :trash,
          Routes.trash_path(conn, :index, id),
          exact: true
        )
      ])
    ]
  end

  @doc """
  Pages of the group "Account and info": the administration of the instance
  for administrators, the own account, the notes of the versions and signing
  out.
  """
  @spec account_items(Plug.Conn.t(), boolean()) :: [item()]
  def account_items(conn, admin?) do
    admin =
      if admin? do
        [
          item(:users, gettext("Users"), :users, Routes.user_admin_path(conn, :index)),
          item(
            :shared_senders,
            dgettext("admin", "Shared Senders"),
            :speakerphone,
            Routes.shared_sender_admin_path(conn, :index)
          ),
          item(
            :instance_stats,
            dgettext("eventletter", "Campaign statistics"),
            :chart_bar,
            Routes.campaign_stats_path(conn, :instance)
          ),
          item(
            :backups,
            dgettext("eventletter", "Backups"),
            :archive,
            Routes.backup_path(conn, :show)
          ),
          item(
            :system_info,
            dgettext("admin", "System Info"),
            :information_circle,
            Routes.instance_admin_path(conn, :show)
          )
        ]
      else
        []
      end

    admin ++
      [
        item(:account, gettext("Account"), :user, Routes.account_path(conn, :edit)),
        item(
          :whats_new,
          dgettext("eventletter", "What's new"),
          :sparkles,
          Routes.whats_new_path(conn, :index)
        ),
        item(:sign_out, gettext("Sign out"), :logout, Routes.auth_path(conn, :logout))
      ]
  end

  @doc """
  The entry "Projects", shown when no project is open.
  """
  @spec projects_item(Plug.Conn.t()) :: item()
  def projects_item(conn) do
    item(:projects, gettext("Projects"), :collection, Routes.project_path(conn, :index),
      exact: true
    )
  end

  @doc """
  Renders the link of `item`. With `sub: true` it is shown indented below its
  page.
  """
  def menu_link(conn, item, opts \\ []) do
    assigns = %{
      item: item,
      active: active?(conn, item),
      sub: Keyword.get(opts, :sub, false)
    }

    ~H"""
    <a
      href={@item.path}
      class={["evm-link", @sub && "evm-link--sub", @active && "evm-link--active"]}
      aria-current={@active && "page"}
    >
      <span class="evm-icon">{render_icon(@item.icon)}</span>
      <span class="evm-text">{soft_hyphens(@item.label)}</span>
    </a>
    """
  end

  @doc """
  Adds soft hyphens after the first part of long German compound words, so a
  narrow tile breaks "Kampagnen-vorlagen" and not "Kampagnenvorla-gen";
  "Veranstaltung" may also break after "Veranstal".
  Other words are left alone.
  """
  @spec soft_hyphens(String.t()) :: String.t()
  def soft_hyphens(label) do
    label
    |> String.replace(~r/(Kampagnen|Veranstaltungs|Projekt|Termin)(?=\p{Ll})/u, "\\1\u00AD")
    |> String.replace(~r/Veranstal(?=tung)/u, "Veranstal\u00AD")
  end

  @doc """
  Whether `item` is the page of the current request.
  """
  @spec active?(Plug.Conn.t(), item()) :: boolean()
  def active?(%{request_path: current}, item) do
    if item.exact do
      current == item.path
    else
      String.starts_with?(current, item.path) and current not in item.exclude
    end
  end

  @doc """
  Whether the current page belongs to `item` or one of its sub-pages.
  """
  @spec open?(Plug.Conn.t(), item()) :: boolean()
  def open?(conn, item), do: active?(conn, item) or Enum.any?(item.sub, &active?(conn, &1))

  @doc """
  Key of the group that holds the current page, or `nil`.
  """
  @spec active_group(Plug.Conn.t(), [group()]) :: atom() | nil
  def active_group(conn, groups) do
    Enum.find_value(groups, fn group ->
      if Enum.any?(group.items, &open?(conn, &1)), do: group.key
    end)
  end

  defp group(key, label, icon, items) do
    %{
      key: key,
      label: label,
      short: short_label(key),
      icon: icon,
      items: Enum.filter(items, & &1.visible)
    }
  end

  @doc "A one-word name of a group, shown below its icon in the narrow bar."
  @spec short_label(atom()) :: String.t()
  def short_label(:contacts), do: gettext("Contacts")
  def short_label(:newsletter), do: gettext("Newsletter")
  def short_label(:events), do: dgettext("eventletter", "Dates")
  def short_label(:project), do: dgettext("eventletter", "Project")
  def short_label(:account), do: dgettext("eventletter", "Account")

  @doc """
  The chip with the initial and the name of the project. It leads back to the
  list of projects.
  """
  attr :href, :string, required: true
  attr :name, :string, required: true
  attr :class, :string, default: nil

  def project_chip(assigns) do
    ~H"""
    <a href={@href} class={["evm-chip", @class]} title={gettext("Back to projects overview")}>
      <span class="evm-chip__mark" aria-hidden="true">
        {@name |> String.trim() |> String.first() |> to_string() |> String.upcase()}
      </span>
      <span class="evm-chip__name">{@name}</span>
      <span class="sr-only">{gettext("Back to projects overview")}</span>
      <span class="evm-chip__arrow">{render_icon(:chevron_down)}</span>
    </a>
    """
  end

  defp item(key, label, icon, path, opts \\ []) do
    %{
      key: key,
      label: label,
      icon: icon,
      path: path,
      exact: Keyword.get(opts, :exact, false),
      exclude: Keyword.get(opts, :exclude, []),
      sub: Keyword.get(opts, :sub, []),
      visible: Keyword.get(opts, :visible, true),
      tile: Keyword.get(opts, :tile, label)
    }
  end
end
