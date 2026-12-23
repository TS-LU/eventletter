defmodule Keila.ContentTemplates.EventTemplates do
  @moduledoc """
  Event templates (ADR 0010, part 2): the content of a recurring kind of
  meeting without a calendar date.

  The payload keeps title, texts, place, start time (local), duration,
  all-day flag, reply mode, deadlines as days before the start, language,
  event type, sender, layout and the PDF files. "New event from template"
  asks for the date and creates a draft event through
  `Keila.Events.create_event/2`; invitees are not added and nothing is sent.
  """
  use Keila.Repo

  alias Keila.ContentTemplates
  alias Keila.ContentTemplates.{ContentTemplate, Files}
  alias Keila.Events
  alias Keila.Events.Event

  @copied_fields ~w(title description location external_url online_meeting_url invitation_text
                    access_code_in_emails signatur template_id time_zone all_day
                    allow_maybe capacity language sender_id type_id reply_mode)
  @extra_fields ~w(start_time duration_minutes reply_deadline_days change_deadline_days)

  @doc "All payload keys of an event template."
  def payload_keys, do: @copied_fields ++ @extra_fields

  @doc """
  Creates an event template from form parameters (strings as sent by the
  form). Only known payload keys are kept.
  """
  @spec create(Keila.Projects.Project.id(), map()) ::
          {:ok, ContentTemplate.t()} | {:error, Ecto.Changeset.t() | :limit_reached}
  def create(project_id, params) do
    ContentTemplates.create_template(project_id, %{
      "kind" => "event",
      "name" => params["name"],
      "description" => params["template_description"],
      "payload" => clean_payload(params["payload"] || %{})
    })
  end

  @doc "Updates name, description and payload of an event template."
  @spec update(ContentTemplate.t(), map()) ::
          {:ok, ContentTemplate.t()} | {:error, Ecto.Changeset.t()}
  def update(%ContentTemplate{kind: :event} = template, params) do
    retained = Map.take(template.payload || %{}, ~w(change_deadline_days access_code_in_emails))

    ContentTemplates.update_template(template, %{
      "name" => params["name"],
      "description" => params["template_description"],
      "payload" => Map.merge(retained, clean_payload(params["payload"] || %{}))
    })
  end

  @doc "Saves an event's content and files as a new template named `name`."
  @spec create_from_event(Event.t(), String.t()) ::
          {:ok, ContentTemplate.t()} | {:error, Ecto.Changeset.t() | :limit_reached}
  def create_from_event(%Event{} = event, name) do
    params = %{
      "kind" => "event",
      "name" => name,
      "payload" => event_payload(event)
    }

    ContentTemplates.create_with_files(
      event.project_id,
      params,
      &Files.copy_from_event(event, &1)
    )
  end

  @doc """
  Creates a draft event on `date` (ISO date in the template's time zone)
  from an event template, with copies of its files. The change history of
  the event records the template.
  """
  @spec create_event(ContentTemplate.t(), String.t(), term()) ::
          {:ok, Event.t()} | {:error, Ecto.Changeset.t() | :invalid_date}
  def create_event(%ContentTemplate{kind: :event} = template, date, actor \\ :system) do
    with {:ok, date} <- parse_date(date) do
      Repo.transaction(fn ->
        case Events.create_event(template.project_id, event_params(template, date)) do
          {:ok, event} ->
            :ok = Files.copy_to_event(template, event)
            Events.audit(event, nil, actor, "created_from_template", nil, template.name)
            event

          {:error, changeset} ->
            Repo.rollback(changeset)
        end
      end)
    end
  end

  @doc "The payload of an event: what an event template keeps."
  @spec event_payload(Event.t()) :: map()
  def event_payload(%Event{} = event) do
    tz = event.time_zone || "Europe/Luxembourg"

    base =
      event
      |> Map.from_struct()
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      |> Map.take(@copied_fields)

    extra =
      case local(event.starts_at, tz) do
        nil ->
          %{}

        start ->
          %{
            "start_time" => if(event.all_day, do: nil, else: Calendar.strftime(start, "%H:%M")),
            "duration_minutes" => duration(event),
            "reply_deadline_days" => days_before(start, local(event.reply_deadline, tz)),
            "change_deadline_days" => days_before(start, local(event.change_deadline, tz))
          }
      end

    base
    |> Map.merge(extra)
    |> clean_payload()
  end

  @doc """
  Parameters for `Keila.Events.create_event/2` from a template and a date.
  """
  @spec event_params(ContentTemplate.t(), Date.t()) :: map()
  def event_params(%ContentTemplate{payload: payload, project_id: project_id}, %Date{} = date) do
    payload = payload || %{}
    tz = payload["time_zone"] || "Europe/Luxembourg"
    all_day? = payload["all_day"] == true
    time = if all_day?, do: ~T[00:00:00], else: parse_time(payload["start_time"])
    starts_at = to_utc(date, time, tz)

    ends_at =
      case {all_day?, payload["duration_minutes"]} do
        {false, minutes} when is_integer(minutes) and minutes > 0 ->
          DateTime.add(starts_at, minutes * 60, :second)

        _ ->
          nil
      end

    payload
    |> Map.take(@copied_fields)
    |> Map.put("starts_at", DateTime.to_iso8601(starts_at))
    |> Map.put("ends_at", ends_at && DateTime.to_iso8601(ends_at))
    |> Map.put("reply_deadline", deadline(date, time, tz, payload["reply_deadline_days"]))
    |> Map.put("change_deadline", deadline(date, time, tz, payload["change_deadline_days"]))
    |> keep_existing("sender_id", &Keila.Mailings.get_project_sender(project_id, &1))
    |> keep_existing("template_id", &Keila.Templates.get_project_template(project_id, &1))
    |> keep_existing("type_id", &Events.get_project_type(project_id, &1))
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end

  # ---------------------------------------------------------------------------

  defp clean_payload(params) do
    params
    |> Map.new(fn {k, v} -> {to_string(k), v} end)
    |> Map.take(payload_keys())
    |> Map.new(fn {k, v} -> {k, normalize(k, v)} end)
    |> Enum.reject(fn {_k, v} -> v in [nil, ""] end)
    |> Map.new()
  end

  defp normalize(key, value)
       when key in ~w(duration_minutes reply_deadline_days change_deadline_days capacity) do
    case value do
      v when is_integer(v) and v >= 0 ->
        v

      v when is_binary(v) ->
        case Integer.parse(String.trim(v)) do
          {n, ""} when n >= 0 -> n
          _ -> nil
        end

      _ ->
        nil
    end
  end

  defp normalize(key, value) when key in ~w(all_day allow_maybe access_code_in_emails),
    do: value in [true, "true", "on"]

  defp normalize("start_time", value) when is_binary(value) do
    case Time.from_iso8601(pad_time(value)) do
      {:ok, time} -> Calendar.strftime(time, "%H:%M")
      _ -> nil
    end
  end

  defp normalize(_key, value) when is_atom(value) and not is_boolean(value) and not is_nil(value),
    do: to_string(value)

  defp normalize("online_meeting_url", value) when is_binary(value), do: String.trim(value)

  defp normalize(_key, value), do: value

  defp pad_time(value), do: if(String.length(value) == 5, do: value <> ":00", else: value)

  defp parse_time(value) when is_binary(value) do
    case Time.from_iso8601(pad_time(value)) do
      {:ok, time} -> time
      _ -> ~T[19:00:00]
    end
  end

  defp parse_time(_), do: ~T[19:00:00]

  defp parse_date(%Date{} = date), do: {:ok, date}

  defp parse_date(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, :invalid_date}
    end
  end

  defp parse_date(_), do: {:error, :invalid_date}

  defp to_utc(date, time, tz) do
    naive = NaiveDateTime.new!(date, time)

    local =
      case DateTime.from_naive(naive, tz) do
        {:ok, dt} -> dt
        {:ambiguous, first, _} -> first
        {:gap, _, after_gap} -> after_gap
        _ -> DateTime.from_naive!(naive, "Etc/UTC")
      end

    DateTime.shift_zone!(local, "Etc/UTC")
  end

  defp deadline(date, time, tz, days) when is_integer(days) and days >= 0,
    do: date |> Date.add(-days) |> to_utc(time, tz) |> DateTime.to_iso8601()

  defp deadline(_date, _time, _tz, _days), do: nil

  defp local(nil, _tz), do: nil

  defp local(%DateTime{} = dt, tz) do
    case DateTime.shift_zone(dt, tz) do
      {:ok, local} -> local
      _ -> dt
    end
  end

  defp duration(%Event{all_day: true}), do: nil
  defp duration(%Event{starts_at: s, ends_at: %DateTime{} = e}), do: div(DateTime.diff(e, s), 60)
  defp duration(_), do: nil

  defp days_before(_start, nil), do: nil

  defp days_before(start, deadline) do
    days = Date.diff(DateTime.to_date(start), DateTime.to_date(deadline))
    if days >= 0, do: days, else: nil
  end

  defp keep_existing(params, key, lookup) do
    case params[key] do
      nil ->
        params

      id ->
        found =
          try do
            lookup.(id) != nil
          rescue
            _ -> false
          end

        if found, do: params, else: Map.delete(params, key)
    end
  end
end
