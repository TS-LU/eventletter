defmodule Keila.Trash do
  @moduledoc """
  Trash for deleted contacts, campaigns, draft events and polls that do not run
  (ADR 0015).

  When one of these items is deleted, a JSON copy of its database row and of
  its dependent rows is stored in `trash_entries` in the same transaction.
  Entries are kept for 30 days (variable `TRASH_DAYS`, a project can set
  fewer) and can be restored or deleted for good before. A restored item gets its old ID back. Its history (activity log,
  sent emails and statistics, files) is not kept. A poll keeps the answers of
  invited people, without their remarks.

  Senders, API keys, users and projects are never put into the trash.
  """

  import Ecto.Query

  alias Keila.Mailings.MessageContent
  alias Keila.Repo
  alias Keila.Trash.Entry

  @retention_days 30

  # Tables copied per kind: the item itself first, then dependent rows by
  # their foreign key column.
  @tables %{
    contact: {"contacts", "email", []},
    campaign:
      {"mailings_campaigns", "subject",
       [
         {"campaign_group_members", "campaign_id"},
         {"campaign_event_blocks", "campaign_id"},
         {"campaign_poll_blocks", "campaign_id"}
       ]},
    event:
      {"events_events", "title",
       [
         {"events_participants", "event_id"},
         {"events_reminder_rules", "event_id"},
         {"campaign_group_events", "event_id"}
       ]},
    poll:
      {"polls", "title",
       [
         {"poll_options", "poll_id"},
         {"poll_participants", "poll_id"},
         {"poll_votes", "poll_id"},
         {"poll_notifications", "poll_id"},
         {"poll_open_settings", "poll_id"},
         {"campaign_group_polls", "poll_id"}
       ]}
  }

  # Rows of these tables are copied by their number. Their place in the table
  # can tell in which order people answered an anonymous poll.
  @numbered ~w(poll_options poll_participants poll_votes poll_notifications)

  # References that are set to NULL on restore when the referenced row no
  # longer exists.
  @optional_refs %{
    "mailings_campaigns" => [
      {"sender_id", "mailings_senders"},
      {"template_id", "templates"},
      {"segment_id", "contacts_segments"}
    ],
    "events_events" => [
      {"sender_id", "mailings_senders"},
      {"template_id", "templates"},
      {"type_id", "events_types"},
      {"series_id", "events_series"}
    ],
    "events_participants" => [{"contact_id", "contacts"}],
    "polls" => [
      {"sender_id", "mailings_senders"},
      {"template_id", "templates"},
      {"event_id", "events_events"}
    ],
    "poll_participants" => [{"contact_id", "contacts"}],
    "poll_notifications" => [{"message_id", "messages"}],
    "poll_open_settings" => [{"sensitive_answered_by_id", "users"}]
  }

  # Rows that are left out on restore when the referenced row no longer
  # exists, because they mean nothing without it.
  @required_refs %{
    "campaign_group_members" => [{"group_id", "campaign_groups"}],
    "campaign_group_events" => [{"group_id", "campaign_groups"}],
    "campaign_group_polls" => [{"group_id", "campaign_groups"}]
  }

  @doc "Days an entry stays in the trash unless the project sets fewer."
  @spec instance_days() :: pos_integer()
  def instance_days do
    value =
      :keila
      |> Application.get_env(__MODULE__, [])
      |> Keyword.get(:days)

    case value && Integer.parse(value) do
      {days, ""} when days >= 1 -> days
      _ -> @retention_days
    end
  end

  @doc "Number of days an entry of this project stays in the trash."
  @spec retention_days(Keila.Projects.Project.id()) :: pos_integer()
  def retention_days(project_id) do
    case Keila.ProjectSettings.get_or_new(project_id).trash_days do
      nil -> instance_days()
      days -> min(days, instance_days())
    end
  end

  @doc """
  Copies the given contacts into the trash. Call this right before the
  contacts are deleted, in the same transaction. `ids` are contact IDs.
  """
  @spec put_contacts([Keila.Contacts.Contact.id()]) :: :ok
  def put_contacts(ids), do: put(:contact, raw_ids(Keila.Contacts.Contact.Id, ids), nil)

  @doc """
  Copies the given campaigns of a project into the trash. Call this right
  before the campaigns are deleted.
  """
  @spec put_campaigns(Keila.Projects.Project.id() | nil, [Keila.Mailings.Campaign.id()]) :: :ok
  def put_campaigns(project_id, ids) do
    project_id = if project_id, do: raw_id(Keila.Projects.Project.Id, project_id)
    put(:campaign, raw_ids(Keila.Mailings.Campaign.Id, ids), project_id)
  end

  @doc "Copies a draft event with its planned participants and reminder rules."
  @spec put_event(Keila.Events.Event.t()) :: :ok
  def put_event(event), do: put(:event, raw_ids(Keila.Events.Event.Id, [event.id]), nil)

  @doc """
  Copies a poll with its options, its participants and their answers. The
  answers to an open date poll have to be deleted before, they are not copied.
  """
  @spec put_poll(Keila.Polls.Poll.t()) :: :ok
  def put_poll(poll), do: put(:poll, raw_ids(Keila.Polls.Poll.Id, [poll.id]), nil)

  defp put(_kind, [], _project_id), do: :ok

  defp put(kind, ids, project_id) do
    {table, label, children} = Map.fetch!(@tables, kind)

    child_sql =
      Enum.map(children, fn {child, fk} ->
        ", jsonb_build_object('table', '#{child}', 'rows', " <>
          "coalesce((SELECT jsonb_agg(#{copied_row(child)}#{copy_order(child)}) FROM #{child} d " <>
          "WHERE d.#{fk} = t.id), '[]'::jsonb))"
      end)

    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    Repo.query!(
      """
      INSERT INTO trash_entries
        (project_id, kind, item_id, label, snapshot, deleted_at, expires_at)
      SELECT t.project_id, $1, t.id, t.#{label},
        jsonb_build_object('tables', jsonb_build_array(
          jsonb_build_object('table', '#{table}', 'rows', jsonb_build_array(to_jsonb(t)))
          #{Enum.join(child_sql)})),
        $2,
        $2::timestamp + make_interval(days => LEAST(
          coalesce((SELECT ps.trash_days FROM project_settings ps
            WHERE ps.project_id = t.project_id), $3), $3)::int)
      FROM #{table} t
      WHERE t.id = ANY($4) AND t.project_id IS NOT NULL
        AND ($5::bigint IS NULL OR t.project_id = $5)
      """,
      [to_string(kind), now, instance_days(), ids, project_id]
    )

    :ok
  end

  # A remark is removed at once when its contact is deleted. A copy in the trash
  # would outlive that, so there is none.
  defp copied_row("poll_participants"), do: "to_jsonb(d) || '{\"remark\": null}'::jsonb"
  defp copied_row(_table), do: "to_jsonb(d)"

  defp copy_order(table) when table in @numbered, do: " ORDER BY d.id"
  defp copy_order(_table), do: ""

  @doc """
  Returns the entries of a project, newest first, paginated.

  Options: `:kind` (atom or nil), `:page`, `:page_size`.
  """
  @spec list(Keila.Projects.Project.id(), keyword()) :: Keila.Pagination.t()
  def list(project_id, opts \\ []) do
    from(e in Entry,
      where: e.project_id == ^project_id,
      where: e.expires_at > ^DateTime.utc_now(:second),
      order_by: [desc: e.deleted_at, desc: e.id],
      select: struct(e, [:id, :project_id, :kind, :item_id, :label, :deleted_at, :expires_at])
    )
    |> filter_kind(Keyword.get(opts, :kind))
    |> Keila.Pagination.paginate(
      page: Keyword.get(opts, :page, 0),
      page_size: Keyword.get(opts, :page_size, 50)
    )
  end

  defp filter_kind(query, nil), do: query
  defp filter_kind(query, kind), do: where(query, [e], e.kind == ^kind)

  @doc "Returns the number of entries per kind of a project."
  @spec counts(Keila.Projects.Project.id()) :: %{atom() => non_neg_integer()}
  def counts(project_id) do
    from(e in Entry,
      where: e.project_id == ^project_id,
      where: e.expires_at > ^DateTime.utc_now(:second),
      group_by: e.kind,
      select: {e.kind, count(e.id)}
    )
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  Restores an entry of the project and removes it from the trash.

  Returns `{:error, :not_found}` if there is no such entry,
  `{:error, :id_taken}` if the item exists again, `{:error, :email_taken}`
  if a contact with the same email address exists
  in the project and `{:error, :conflict}` for any other clash with existing
  data.
  """
  @spec restore(Keila.Projects.Project.id(), Entry.id()) ::
          {:ok, Entry.t()} | {:error, :not_found | :id_taken | :email_taken | :conflict}
  def restore(project_id, entry_id) do
    Repo.transaction(fn ->
      with {:ok, entry} <- lock_entry(project_id, entry_id),
           :ok <- check_restorable(entry),
           :ok <- insert_rows(entry) do
        after_restore(entry)
        Repo.delete!(entry)
        entry
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp lock_entry(project_id, entry_id) do
    with {:ok, entry_id} <- Ecto.Type.cast(Entry.Id, entry_id),
         %Entry{} = entry <-
           from(e in Entry,
             where: e.id == ^entry_id and e.project_id == ^project_id,
             where: e.expires_at > ^DateTime.utc_now(:second),
             lock: "FOR UPDATE"
           )
           |> Repo.one() do
      {:ok, entry}
    else
      _ -> {:error, :not_found}
    end
  rescue
    Ecto.Query.CastError -> {:error, :not_found}
  end

  defp check_restorable(entry) do
    {table, _label, _children} = Map.fetch!(@tables, entry.kind)

    if Repo.exists?(from(t in table, where: t.id == ^entry.item_id)),
      do: {:error, :id_taken},
      else: check_kind(entry)
  end

  defp check_kind(%Entry{kind: :contact} = entry) do
    [row] = rows(entry, "contacts")

    taken? =
      Repo.exists?(
        from(c in "contacts",
          where: c.project_id == ^row["project_id"] and c.email == ^row["email"]
        )
      )

    if taken?, do: {:error, :email_taken}, else: :ok
  end

  defp check_kind(_entry), do: :ok

  defp insert_rows(entry) do
    Enum.each(entry.snapshot["tables"], fn %{"table" => table, "rows" => rows} ->
      rows =
        rows
        |> prepare_rows(table)
        |> clear_missing_refs(table)
        |> drop_missing_refs(table)
        |> revoke_links(table)

      if rows != [] do
        Repo.query!(
          "INSERT INTO #{safe_table!(table)} " <>
            "SELECT * FROM jsonb_populate_recordset(NULL::#{table}, $1::jsonb)",
          [rows]
        )
      end
    end)
  rescue
    error in Postgrex.Error ->
      if error.postgres &&
           error.postgres.code in [:unique_violation, :foreign_key_violation, :not_null_violation],
         do: {:error, :conflict},
         else: reraise(error, __STACKTRACE__)
  end

  defp safe_table!(table) do
    known =
      Enum.flat_map(@tables, fn {_, {t, _, children}} ->
        [t | Enum.map(children, &elem(&1, 0))]
      end)

    if table in known, do: table, else: raise(ArgumentError, "unknown table #{table}")
  end

  # A restored campaign is a draft again: its emails and statistics are gone.
  defp prepare_rows(rows, "mailings_campaigns"),
    do: Enum.map(rows, &Map.merge(&1, %{"sent_at" => nil, "scheduled_for" => nil}))

  # Options are inserted after the poll, so the chosen option is set later.
  # Entries trashed before an update lack the columns added by it.
  defp prepare_rows(rows, "polls") do
    Enum.map(rows, fn row ->
      %{"notify_organizers" => false, "allow_maybe" => true}
      |> Map.merge(row)
      |> Map.put("chosen_option_id", nil)
    end)
  end

  # A restored answer is no news to the organisers.
  defp prepare_rows(rows, "poll_participants"),
    do: Enum.map(rows, &Map.put(&1, "notice_pending", false))

  # The job of an email that had not been sent is gone. Without its row, the
  # email can be sent again.
  defp prepare_rows(rows, "poll_notifications") do
    pending = Ecto.Enum.mappings(Keila.Polls.Notification, :state)[:pending]
    Enum.reject(rows, &(&1["state"] == pending))
  end

  defp prepare_rows(rows, _table), do: rows

  # As when a contact of an existing poll is deleted: the personal link stops
  # working.
  defp revoke_links(rows, "poll_participants") do
    Enum.map(rows, fn
      %{"contact_id" => nil} = row -> Map.update!(row, "link_version", &(&1 + 1))
      row -> row
    end)
  end

  defp revoke_links(rows, _table), do: rows

  defp drop_missing_refs(rows, table) do
    @required_refs
    |> Map.get(table, [])
    |> Enum.reduce(rows, fn {column, ref_table}, rows ->
      existing = existing_ids(rows, column, ref_table)
      Enum.filter(rows, &MapSet.member?(existing, &1[column]))
    end)
  end

  defp existing_ids(rows, column, ref_table) do
    ids = rows |> Enum.map(& &1[column]) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    if ids == [],
      do: MapSet.new(),
      else:
        Repo.query!("SELECT id FROM #{ref_table} WHERE id = ANY($1)", [ids]).rows
        |> List.flatten()
        |> MapSet.new()
  end

  defp clear_missing_refs(rows, table) do
    @optional_refs
    |> Map.get(table, [])
    |> Enum.reduce(rows, fn {column, ref_table}, rows ->
      existing = existing_ids(rows, column, ref_table)

      Enum.map(rows, fn row ->
        if row[column] && !MapSet.member?(existing, row[column]),
          do: Map.put(row, column, nil),
          else: row
      end)
    end)
  end

  # A deleted occurrence of a series is marked as skipped (ADR 0006). When it
  # comes back, it is no longer skipped.
  defp after_restore(%Entry{kind: :event} = entry) do
    with [%{"series_id" => series_id, "occurrence_date" => date}] when not is_nil(series_id) <-
           rows(entry, "events_events"),
         [series_id] <- current_series_id(entry.item_id) do
      Repo.query!(
        "UPDATE events_series SET skipped_dates = array_remove(skipped_dates, $1::date) WHERE id = $2",
        [Date.from_iso8601!(date), series_id]
      )
    end

    :ok
  end

  defp after_restore(%Entry{kind: :poll} = entry) do
    with [%{"id" => id, "chosen_option_id" => chosen}] when not is_nil(chosen) <-
           rows(entry, "polls") do
      Repo.query!("UPDATE polls SET chosen_option_id = $1 WHERE id = $2", [chosen, id])
    end

    :ok
  end

  defp after_restore(_entry), do: :ok

  defp current_series_id(event_id) do
    Repo.query!(
      "SELECT series_id FROM events_events WHERE id = $1 AND series_id IS NOT NULL",
      [event_id]
    ).rows
    |> List.flatten()
  end

  @doc """
  Labels of the trashed campaigns of the projects that use one of the segments.
  A restored campaign is a draft again, also one that was sent, and without its
  segment it would go to all contacts.
  """
  def unsent_campaign_labels(project_ids, segment_ids) do
    # the snapshot holds the numbers of the database
    segment_ids = raw_ids(Keila.Contacts.Segment.Id, segment_ids)

    # an expired entry cannot be restored, so it needs no segment any more
    from(e in Entry,
      where: e.kind == :campaign and e.project_id in ^project_ids,
      where: e.expires_at > ^DateTime.utc_now(:second),
      order_by: e.id
    )
    |> Repo.all()
    |> Enum.filter(fn entry ->
      Enum.any?(
        rows(entry, "mailings_campaigns"),
        &(&1["segment_id"] in segment_ids)
      )
    end)
    |> Enum.map(& &1.label)
  end

  defp rows(entry, table) do
    Enum.find_value(entry.snapshot["tables"], [], fn
      %{"table" => ^table, "rows" => rows} -> rows
      _ -> nil
    end)
  end

  @doc """
  Deletes entries of a project for good. Returns the kinds of the deleted
  entries.
  """
  @spec delete(Keila.Projects.Project.id(), [Entry.id()]) :: [atom()]
  def delete(project_id, entry_ids) do
    entry_ids = cast_ids(entry_ids)

    from(e in Entry, where: e.project_id == ^project_id and e.id in ^entry_ids)
    |> delete_entries()
  end

  defp delete_entries(query) do
    {:ok, kinds} =
      Repo.transaction(fn ->
        entries = Repo.all(from(e in query, select: {e.id, e.kind}, lock: "FOR UPDATE"))
        ids = Enum.map(entries, &elem(&1, 0))

        erase_poll_emails(ids)
        Repo.delete_all(from(e in Entry, where: e.id in ^ids))
        Enum.map(entries, &elem(&1, 1))
      end)

    kinds
  end

  # As when the answers of a poll are deleted (`Keila.Polls.Retention`): the
  # emails no longer tell who was invited or reminded.
  defp erase_poll_emails(entry_ids) do
    from(e in Entry,
      where: e.id in ^entry_ids and e.kind == :poll,
      join: t in fragment("LATERAL jsonb_array_elements(? -> 'tables')", e.snapshot),
      on: fragment("? ->> 'table' = 'poll_notifications'", t),
      join: r in fragment("LATERAL jsonb_array_elements(? -> 'rows')", t),
      on: fragment("? ->> 'message_id' IS NOT NULL", r),
      select: fragment("(? ->> 'message_id')::bigint", r)
    )
    |> MessageContent.with_ids()
    |> MessageContent.erase()
  end

  defp cast_ids(ids) do
    Enum.flat_map(ids, fn id ->
      case Entry.Id.dump(id) do
        {:ok, _} -> [id]
        _ -> []
      end
    end)
  end

  @doc "Deletes all entries whose time in the trash has passed."
  @spec purge_expired(DateTime.t()) :: non_neg_integer()
  def purge_expired(now \\ DateTime.utc_now()) do
    from(e in Entry, where: e.expires_at <= ^now) |> delete_entries() |> length()
  end

  defp raw_ids(id_module, ids) do
    Enum.flat_map(ids, fn id ->
      case raw_id(id_module, id) do
        nil -> []
        id -> [id]
      end
    end)
  end

  defp raw_id(_id_module, id) when is_integer(id), do: id

  defp raw_id(id_module, id) do
    case id_module.dump(id) do
      {:ok, id} -> id
      _ -> nil
    end
  end
end
