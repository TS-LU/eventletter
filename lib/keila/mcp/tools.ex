defmodule Keila.Mcp.Tools do
  @moduledoc """
  The tools an AI assistant can call (ADR 0041).

  Every tool only reads, and only in the project of the caller. Each one needs
  the permission that the page with the same content needs (ADR 0028). The results
  are built field by field from an explicit list, so that a new column of a
  table never becomes visible by itself. Email addresses and other details of
  contacts, remarks, access codes, meeting links and signatures are not part of
  any result. Two tools return names with replies or answers; they exist only
  where `Keila.Mcp.PersonalData` allows it (ADR 0043). Links and email addresses inside texts are replaced, because a
  link can be personal or open a meeting.
  """

  import Ecto.Query
  alias Keila.{Contacts, Events, Mailings, Polls, Roles}
  alias Keila.Events.{Event, Participant}
  alias Keila.Mailings.Campaign
  alias Keila.Polls.Poll

  @default_limit 25
  @max_limit 50
  @max_text 4000

  # With a scheme, beginning with www, or a host followed by a path
  @link ~r{(?:[a-z][a-z0-9+.\-]*://|www\.)\S+|(?<![@\pL\pN.\-])(?:[\pL\pN\-]+\.)+\pL\pL+(?::\d+)?[/?#]\S+}iu
  @email ~r{[^\s@<>"'(),;:]+@[^\s@<>"'(),;:]+\.\pL\pL+(?:[/?#]\S*)?}u

  # Opens and clicks are left out below this number of recipients, so that a
  # number does not point to a person (the same limit as in ADR 0035).
  @min_recipients 5

  @limit %{
    "type" => "integer",
    "minimum" => 1,
    "maximum" => @max_limit,
    "description" => "How many to return, #{@default_limit} if not given"
  }
  @offset %{
    "type" => "integer",
    "minimum" => 0,
    "maximum" => 1_000_000,
    "description" => "How many to skip, for the next page"
  }

  @tools [
    %{
      name: "get_campaign",
      permission: :view,
      title: "Show an email campaign",
      description:
        "One email campaign with its status and, once it is sent, the number of recipients, failures and unsubscribes. Opens and clicks are included only if they were measured; link_clicks counts clicks, not people.",
      properties: %{"id" => %{"type" => "string", "description" => "Id from list_campaigns"}},
      required: ["id"]
    },
    %{
      name: "get_event",
      permission: :participants,
      title: "Show an event",
      description:
        "One event with its description and the number of people per reply. Names of participants are not included.",
      properties: %{"id" => %{"type" => "string", "description" => "Id from list_events"}},
      required: ["id"]
    },
    %{
      name: "list_campaigns",
      permission: :view,
      title: "List email campaigns",
      description: "The email campaigns of the project, last changed first.",
      properties: %{
        "status" => %{
          "type" => "string",
          "enum" => ["all", "draft", "scheduled", "sent"],
          "description" => "Only campaigns with this status, all if not given"
        },
        "limit" => @limit,
        "offset" => @offset
      },
      required: []
    },
    %{
      name: "list_events",
      permission: :view,
      title: "List events",
      description: "The events of the project with the number of people per reply.",
      properties: %{
        "period" => %{
          "type" => "string",
          "enum" => ["upcoming", "past", "all"],
          "description" => "upcoming (soonest first, if not given), past or all (latest first)"
        },
        "limit" => @limit,
        "offset" => @offset
      },
      required: []
    },
    %{
      name: "list_groups",
      permission: :contacts,
      title: "List contact groups",
      description:
        "The contact groups of the project with the number of active contacts, without the contacts themselves.",
      properties: %{"limit" => @limit, "offset" => @offset},
      required: []
    },
    %{
      name: "list_participants",
      permission: :participants,
      personal: true,
      title: "List the participants of an event",
      description:
        "The people invited to an event with their name and reply. Personal data: use them only for what the user asked. A name can be empty.",
      properties: %{
        "event_id" => %{"type" => "string", "description" => "Id from list_events"},
        "limit" => @limit,
        "offset" => @offset
      },
      required: ["event_id"]
    },
    %{
      name: "list_poll_answers",
      permission: :participants,
      personal: true,
      title: "List the answers to a poll",
      description:
        "The people who answered a poll with their name and what they chose, as numbers of the options. Personal data: use them only for what the user asked. Not available for anonymous polls and polls with a public link.",
      properties: %{
        "poll_id" => %{"type" => "string", "description" => "Id from list_polls"},
        "limit" => @limit,
        "offset" => @offset
      },
      required: ["poll_id"]
    },
    %{
      name: "list_polls",
      permission: :view,
      title: "List polls",
      description:
        "The polls of the project with the number of people invited and answered, without the answers.",
      properties: %{"limit" => @limit, "offset" => @offset},
      required: []
    }
  ]

  @names Enum.map(@tools, & &1.name)

  @doc "The names of all tools."
  @spec names() :: [String.t()]
  def names, do: @names

  @personal for %{personal: true, name: name} <- @tools, do: name

  @doc "Whether a tool returns names of people, in `people` of its result."
  @spec personal?(String.t()) :: boolean()
  def personal?(name), do: name in @personal

  @doc """
  The tools a role may use as `tools/list` returns them, always in the same
  order. `personal?` says whether those with names are among them.
  """
  @spec list(Roles.role(), boolean()) :: [map()]
  def list(role, personal?) do
    for tool <- @tools,
        Roles.allows?(role, tool.permission),
        personal? or not personal?(tool.name) do
      %{
        "name" => tool.name,
        "title" => tool.title,
        "description" => tool.description,
        "inputSchema" => %{
          "type" => "object",
          "properties" => tool.properties,
          "required" => tool.required,
          "additionalProperties" => false
        },
        "annotations" => %{
          "readOnlyHint" => true,
          "destructiveHint" => false,
          "openWorldHint" => false
        }
      }
    end
  end

  @doc """
  Calls a tool for a project. `{:error, message}` is a mistake the assistant
  can correct; an unknown name is `:unknown_tool`.
  """
  @spec call(Keila.Projects.Project.id(), Roles.role(), boolean(), String.t(), map()) ::
          {:ok, map()} | {:error, String.t()} | :unknown_tool
  def call(project_id, role, personal?, name, args) do
    case Enum.find(@tools, &(&1.name == name)) do
      nil ->
        :unknown_tool

      tool ->
        cond do
          not Roles.allows?(role, tool.permission) ->
            {:error, "The role of the user in this project does not allow this"}

          personal?(name) and not personal? ->
            {:error, "This project does not give names and answers to this assistant"}

          true ->
            with :ok <- validate(tool, args), do: run(name, project_id, args)
        end
    end
  end

  defp validate(_tool, args) when not is_map(args), do: {:error, "arguments must be an object"}

  defp validate(tool, args) do
    unknown = Map.keys(args) -- Map.keys(tool.properties)
    missing = tool.required -- Map.keys(args)

    cond do
      unknown != [] ->
        {:error, "Unknown argument: #{Enum.join(unknown, ", ")}"}

      missing != [] ->
        {:error, "Missing argument: #{Enum.join(missing, ", ")}"}

      true ->
        Enum.find_value(args, :ok, fn {key, value} ->
          if not valid?(tool.properties[key], value), do: {:error, "Invalid value for #{key}"}
        end)
    end
  end

  defp valid?(%{"enum" => values}, value), do: value in values
  defp valid?(%{"type" => "string"}, value), do: is_binary(value)

  defp valid?(%{"type" => "integer"} = schema, value),
    do: is_integer(value) and value >= schema["minimum"] and value <= (schema["maximum"] || value)

  defp run("list_events", project_id, args) do
    period = %{"past" => :past, "all" => :all}[args["period"]] || :upcoming
    {events, meta} = project_id |> Events.get_project_events(period: period) |> page(args)
    counts = Events.counts_by_event(events)

    {:ok, Map.put(meta, "events", Enum.map(events, &event(&1, counts[&1.id])))}
  end

  defp run("get_event", project_id, %{"id" => id}) do
    with {:ok, _} <- Event.Id.dump(id),
         %Event{} = event <- Events.get_project_event(project_id, id) do
      details = %{
        "description" => text(event.description),
        "reply_deadline" => event.reply_deadline,
        "waiting_list" => event.waitlist_enabled
      }

      {:ok, %{"event" => event |> event(Events.counts(event)) |> Map.merge(details)}}
    else
      _ -> {:error, "There is no event with this id in the project"}
    end
  end

  defp run("list_campaigns", project_id, args) do
    status = args["status"] || "all"

    query = Campaign |> where([c], c.project_id == ^project_id) |> with_status(status)
    {limit, offset} = window(args)

    campaigns =
      query
      |> order_by([c], desc: c.updated_at, desc: c.id)
      |> limit(^limit)
      |> offset(^offset)
      |> select([c], struct(c, [:id, :subject, :scheduled_for, :sent_at, :updated_at]))
      |> Keila.Repo.all()

    {:ok,
     %{
       "total" => Keila.Repo.aggregate(query, :count),
       "offset" => offset,
       "campaigns" => Enum.map(campaigns, &campaign/1)
     }}
  end

  defp run("get_campaign", project_id, %{"id" => id}) do
    with {:ok, _} <- Campaign.Id.dump(id),
         %Campaign{} = campaign <- Mailings.get_project_campaign(project_id, id) do
      details = %{
        "preview_text" => text(campaign.preview_text),
        "group" => campaign.segment && text(campaign.segment.name),
        "numbers" => campaign_numbers(campaign)
      }

      {:ok, %{"campaign" => Map.merge(campaign(campaign), details)}}
    else
      _ -> {:error, "There is no campaign with this id in the project"}
    end
  end

  defp run("list_groups", project_id, args) do
    {segments, meta} = project_id |> Contacts.get_project_segments() |> page(args)

    groups =
      Enum.map(segments, fn segment ->
        # The contacts a campaign to this group would reach
        filter = %{
          "$and" => [Events.Registrations.audience_filter(segment), %{"status" => "active"}]
        }

        %{
          "id" => segment.id,
          "name" => text(segment.name),
          "active_contacts" => Contacts.get_project_contacts_count(project_id, filter: filter)
        }
      end)

    {:ok, Map.put(meta, "groups", groups)}
  end

  defp run("list_polls", project_id, args) do
    {polls, meta} = project_id |> Polls.list_project_polls() |> page(args)
    counts = Polls.participant_counts(polls)

    polls =
      Enum.map(polls, fn poll ->
        %{
          "id" => poll.id,
          "title" => text(poll.title),
          "kind" => poll.kind,
          "status" => poll.state,
          "closes_at" => poll.closes_at,
          "options" => length(poll.options),
          "invited" => counts[poll.id].invited,
          "answered" => counts[poll.id].answered
        }
      end)

    {:ok, Map.put(meta, "polls", polls)}
  end

  defp run("list_participants", project_id, %{"event_id" => id} = args) do
    with {:ok, _} <- Event.Id.dump(id),
         %Event{} = event <- Events.get_project_event(project_id, id) do
      {participants, meta} =
        event
        |> Events.get_event_participants()
        |> Enum.filter(& &1.contact)
        |> without_special(project_id, & &1.contact_id)
        |> page(args)

      people = Enum.map(participants, &%{"name" => name(&1.contact), "reply" => &1.state})
      {:ok, Map.put(meta, "people", people)}
    else
      _ -> {:error, "There is no event with this id in the project"}
    end
  end

  defp run("list_poll_answers", project_id, %{"poll_id" => id} = args) do
    with {:ok, _} <- Poll.Id.dump(id),
         %Poll{} = poll <- Polls.get_project_poll(project_id, id) do
      if poll.anonymous or Polls.Open.settings(poll),
        do: {:error, "The answers to this poll are not available"},
        else: {:ok, poll_answers(poll, args)}
    else
      _ -> {:error, "There is no poll with this id in the project"}
    end
  end

  defp poll_answers(poll, args) do
    numbers = poll.options |> Enum.map(&to_string(&1.id)) |> Enum.with_index(1)

    {answers, meta} =
      poll
      |> Polls.answers_by_person()
      |> without_special(poll.project_id, fn {participant, _} -> participant.contact_id end)
      |> page(args)

    people =
      Enum.map(answers, fn {participant, answers} ->
        %{
          "name" => name(participant.contact),
          "answers" =>
            for(
              {id, number} <- numbers,
              answer = answers[id],
              do: %{"number" => number, "answer" => answer}
            )
        }
      end)

    options =
      for {label, number} <- poll |> Polls.option_labels() |> Enum.with_index(1),
          do: %{"number" => number, "option" => text(label)}

    Map.merge(meta, %{"options" => options, "people" => people})
  end

  # Who ever consented to special categories of data in this project did so for
  # the organisers only. This stays so after the consent was withdrawn.
  defp without_special(people, project_id, contact_id) do
    special =
      from(p in Participant,
        where: p.project_id == ^project_id and not is_nil(p.contact_id),
        where: not is_nil(p.art9_consent_at) or not is_nil(p.consent_withdrawn_at),
        distinct: true,
        select: p.contact_id
      )
      |> Keila.Repo.all()
      |> MapSet.new()

    Enum.reject(people, &(contact_id.(&1) in special))
  end

  # Without the email address, also when there is no name
  defp name(contact) do
    case [contact.first_name, contact.last_name] |> Enum.join(" ") |> String.trim() do
      "" -> nil
      name -> text(name)
    end
  end

  defp event(event, counts) do
    %{
      "id" => event.id,
      "title" => text(event.title),
      "location" => text(event.location),
      "starts_at" => event.starts_at,
      "ends_at" => event.ends_at,
      "time_zone" => event.time_zone,
      "all_day" => event.all_day,
      "status" => event.state,
      "capacity" => event.capacity,
      "replies" => counts
    }
  end

  defp campaign(campaign) do
    %{
      "id" => campaign.id,
      "subject" => text(campaign.subject),
      "status" => campaign_status(campaign),
      "scheduled_for" => campaign.scheduled_for,
      "sent_at" => campaign.sent_at,
      "updated_at" => campaign.updated_at
    }
  end

  defp with_status(query, "all"), do: query
  defp with_status(query, "sent"), do: where(query, [c], not is_nil(c.sent_at))

  defp with_status(query, "scheduled"),
    do: where(query, [c], is_nil(c.sent_at) and not is_nil(c.scheduled_for))

  defp with_status(query, "draft"),
    do: where(query, [c], is_nil(c.sent_at) and is_nil(c.scheduled_for))

  defp campaign_status(%{sent_at: sent_at}) when not is_nil(sent_at), do: "sent"
  defp campaign_status(%{scheduled_for: at}) when not is_nil(at), do: "scheduled"
  defp campaign_status(_campaign), do: "draft"

  defp campaign_numbers(%{sent_at: nil}), do: nil

  defp campaign_numbers(campaign) do
    stats = Mailings.get_campaign_stats(campaign.id)

    numbers = %{
      "recipients" => stats.recipients_count,
      "sent" => stats.sent_count,
      "failed" => stats.failed_count
    }

    if stats.recipients_count >= @min_recipients do
      numbers
      |> Map.put("unsubscribed", stats.unsubscribe_count)
      |> put_measured("opened", stats.open_count)
      |> put_measured("clicked", stats.click_count)
      |> put_measured("link_clicks", Keila.Tracking.get_click_total(campaign.id))
    else
      numbers
    end
  end

  # Zero can also mean that nothing was measured, so it is left out.
  defp put_measured(numbers, _name, 0), do: numbers
  defp put_measured(numbers, name, count), do: Map.put(numbers, name, count)

  defp window(args), do: {args["limit"] || @default_limit, args["offset"] || 0}

  defp page(items, args) do
    {limit, offset} = window(args)
    {Enum.slice(items, offset, limit), %{"total" => length(items), "offset" => offset}}
  end

  defp text(nil), do: nil

  defp text(text) do
    text = text |> String.replace(@link, "[link]") |> String.replace(@email, "[email]")

    if String.length(text) > @max_text,
      do: String.slice(text, 0, @max_text) <> " […]",
      else: text
  end
end
