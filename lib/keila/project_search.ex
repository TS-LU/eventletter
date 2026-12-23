defmodule Keila.ProjectSearch do
  @moduledoc """
  Search in one project: titles and places of events, titles of polls and
  subjects of email campaigns.

  Every word of the query has to occur, in any order. Upper and lower case and
  accents do not matter, and "ß" is found by "ss". Only the live tables are read, so nothing in the trash
  is found. Replies to events and answers to polls, named or anonymous, are not
  searched.

  The caller passes the project and the kinds that the role of the person may
  see.
  """
  import Ecto.Query
  alias Keila.Events
  alias Keila.Events.Event
  alias Keila.Mailings.Campaign
  alias Keila.Polls.Poll
  alias Keila.Repo

  @kinds [:events, :polls, :campaigns]
  @per_kind 20
  @min_length 2
  @max_length 100

  # PostgreSQL and `fold/1` change the same letters, so both sides are compared
  # in the same form: composed (NFC), accented letters as their base letter and
  # "ß" as "ss". No database extension is needed.
  @accented "àáâãäåçèéêëìíîïñòóôõöùúûüýÿąćęłńśźżčďěňřšťžůőű"
  @plain "aaaaaaceeeeiiiinooooouuuuyyacelnszzcdenrstzuou"
  @from String.upcase(@accented) <> @accented
  @to @plain <> @plain
  @fold_map Map.new(Enum.zip(String.graphemes(@accented), String.graphemes(@plain)))

  @type kind :: :events | :polls | :campaigns
  @type section :: %{items: [struct()], more?: boolean()}

  @doc "All kinds, in the order of the page."
  @spec kinds() :: [kind()]
  def kinds, do: @kinds

  @doc """
  The query as it is searched for: without control characters and surplus
  spaces, at most #{@max_length} characters. Anything that is not text is empty.
  """
  @spec clean(term()) :: String.t()
  def clean(query) when is_binary(query) do
    if String.valid?(query) do
      query
      |> String.replace(~r/[\p{Cc}\s]+/u, " ")
      |> String.trim()
      |> String.slice(0, @max_length)
      |> String.trim()
    else
      ""
    end
  end

  def clean(_query), do: ""

  @doc "Whether a cleaned query can be searched for."
  @spec status(String.t()) :: :empty | :too_short | :ok
  def status(""), do: :empty

  def status(query) do
    if String.length(query) < @min_length, do: :too_short, else: :ok
  end

  @doc """
  Searches the given kinds of a project. Every kind has at most #{@per_kind}
  items; `more?` says that there are others.

  Events that are not over come first, the next one on top, then past ones, the
  latest on top. Polls and campaigns are sorted with the newest on top.
  """
  @spec search(Keila.Projects.Project.id(), String.t(), [kind()]) :: %{kind() => section()}
  def search(project_id, query, kinds \\ @kinds) do
    query = clean(query)

    if status(query) == :ok do
      words = query |> fold() |> String.split(" ", trim: true)
      Map.new(kinds, &{&1, section(find(&1, project_id, words))})
    else
      %{}
    end
  end

  defp section(items) do
    {items, rest} = Enum.split(items, @per_kind)
    %{items: items, more?: rest != []}
  end

  # One item more than shown tells whether there are others.
  defp find(:events, project_id, words) do
    now = DateTime.utc_now()

    events =
      from(e in Event, where: e.project_id == ^project_id, preload: :type)
      |> matching(:events, words)

    upcoming =
      events
      |> Events.by_period(:upcoming, now)
      |> order_by([e], asc: e.starts_at, asc: e.id)
      |> limit(^(@per_kind + 1))
      |> Repo.all()

    past =
      events
      |> Events.by_period(:past, now)
      |> order_by([e], desc: e.starts_at, desc: e.id)
      |> limit(^(@per_kind + 1 - length(upcoming)))
      |> Repo.all()

    upcoming ++ past
  end

  defp find(:polls, project_id, words) do
    from(p in Poll,
      where: p.project_id == ^project_id,
      order_by: [desc: p.inserted_at, desc: p.id],
      limit: ^(@per_kind + 1)
    )
    |> matching(:polls, words)
    |> Repo.all()
  end

  defp find(:campaigns, project_id, words) do
    from(c in Campaign,
      where: c.project_id == ^project_id,
      order_by: [
        desc: fragment("coalesce(?, ?, ?)", c.sent_at, c.scheduled_for, c.updated_at),
        desc: c.id
      ],
      limit: ^(@per_kind + 1),
      select: struct(c, [:id, :project_id, :subject, :sent_at, :scheduled_for, :updated_at])
    )
    |> matching(:campaigns, words)
    |> Repo.all()
  end

  defp matching(queryable, kind, words),
    do: Enum.reduce(words, queryable, &where(&2, ^contains(kind, &1)))

  defp contains(:events, word) do
    pattern = pattern(word)

    dynamic(
      [e],
      fragment(
        "replace(lower(translate(normalize(concat_ws(' ', ?, ?), NFC), ?, ?)), 'ß', 'ss') LIKE ?",
        e.title,
        e.location,
        ^@from,
        ^@to,
        ^pattern
      )
    )
  end

  defp contains(:polls, word) do
    pattern = pattern(word)

    dynamic(
      [p],
      fragment(
        "replace(lower(translate(normalize(?, NFC), ?, ?)), 'ß', 'ss') LIKE ?",
        p.title,
        ^@from,
        ^@to,
        ^pattern
      )
    )
  end

  defp contains(:campaigns, word) do
    pattern = pattern(word)

    dynamic(
      [c],
      fragment(
        "replace(lower(translate(normalize(?, NFC), ?, ?)), 'ß', 'ss') LIKE ?",
        c.subject,
        ^@from,
        ^@to,
        ^pattern
      )
    )
  end

  # `%`, `_` and `\` are searched for as written.
  defp pattern(word), do: "%" <> String.replace(word, ~r/([\\%_])/, "\\\\\\1") <> "%"

  defp fold(text) do
    text
    |> String.normalize(:nfc)
    |> String.downcase()
    |> String.graphemes()
    |> Enum.map_join(&Map.get(@fold_map, &1, &1))
    |> String.replace("ß", "ss")
  end
end
