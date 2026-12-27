defmodule Keila.Events.Answers do
  @moduledoc """
  Answers to the questions of an event and the names of guests (ADR 0044).

  They belong to a participant and exist only while that person attends or may
  attend. A project has to name who is responsible for the data before anything
  is asked (see `Keila.Privacy`).

  An answer is stored as text under the id of its question. An answer about
  health is stored only with the explicit consent for that question, as
  `%{"value" => ..., "consent_at" => ..., "consent_version" => ...,
  "consent_locale" => ..., "purpose" => ..., "question" => ...}`, so the proof
  of the consent goes with the answer. `"question"` is the fingerprint of the
  wording and purpose the person saw; a consent never carries over to another.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Events.{Event, Participant, Question, Registration, Registrations}
  alias Keila.Privacy

  @max_answer 500
  @max_name 100
  # Version of the wording of the consent to health data. It is independent of
  # `Keila.Privacy.consent_version/0`, so changing it keeps that consent valid.
  @health_consent_version "2026-12-24"
  @health_days 7

  @doc "Days after an event that answers about health are kept."
  def health_days, do: @health_days

  @doc "Whether the event has questions or asks for the names of guests."
  @spec configured?(Event.t()) :: boolean()
  def configured?(%Event{} = event), do: event.questions != [] or guest_names?(event)

  @doc "Whether the public pages ask anything besides the reply."
  @spec asked?(Event.t()) :: boolean()
  def asked?(%Event{} = event), do: configured?(event) and Privacy.ready?(event.project_id)

  @doc "Whether the event asks for the names of guests."
  @spec guest_names?(Event.t()) :: boolean()
  def guest_names?(%Event{ask_guest_names: asks, max_guests: max}), do: asks == true and max > 0

  @doc "Whether a question asks about health."
  @spec health?(Question.t()) :: boolean()
  def health?(%Question{health_purpose: purpose}), do: not is_nil(purpose)

  @doc "The text of a stored answer, or `nil`."
  @spec value(map() | nil, Question.t()) :: String.t() | nil
  def value(answers, %Question{id: id} = question) when is_map(answers) do
    case answers[id] do
      %{"value" => value} -> if health?(question), do: value
      value when is_binary(value) -> if not health?(question), do: value
      _ -> nil
    end
  end

  def value(_answers, _question), do: nil

  @doc """
  Identifies what a consent was given for: the wording and the purpose of a
  question about health. `nil` for any other question.
  """
  @spec fingerprint(Question.t()) :: String.t() | nil
  def fingerprint(%Question{health_purpose: nil}), do: nil

  def fingerprint(%Question{health_purpose: purpose, label: label}) do
    :crypto.hash(:sha256, "#{purpose}\n#{label}")
    |> Base.url_encode64(padding: false)
    |> binary_part(0, 22)
  end

  @doc """
  What can be stored of the fields of a form: only the own questions of the
  event, texts cut to #{@max_answer} characters, choices only of the listed
  options, answers about health only with their ticked consent.

  `consents` maps question ids to `"true"`, `seen` to the fingerprint of the
  question the form showed. `previous` are the answers stored before; an
  unchanged answer keeps the time of its consent.
  """
  @spec clean(Event.t(), term(), term(), term(), map() | nil) :: map() | nil
  def clean(%Event{} = event, params, consents, seen, previous \\ nil) do
    params = if is_map(params), do: params, else: %{}
    consents = current_consents(event, consents, seen)

    compact(
      for %Question{id: id} = question <- asked_questions(event),
          value = valid(question, params[id]) do
        cond do
          not health?(question) -> {id, value}
          consents[id] == "true" -> {id, consented(event, question, value, previous)}
          true -> {id, nil}
        end
      end
    )
  end

  @doc "The ticked consents that were given for the questions as they are now."
  @spec current_consents(Event.t(), term(), term()) :: map()
  def current_consents(%Event{questions: questions}, consents, seen)
      when is_map(consents) and is_map(seen) do
    for %Question{id: id} = question <- questions,
        consents[id] == "true" and seen[id] == fingerprint(question),
        into: %{},
        do: {id, "true"}
  end

  def current_consents(_event, _consents, _seen), do: %{}

  @doc """
  Checks stored answers again, for example those of a registration that is
  confirmed after the questions were changed.
  """
  @spec revalidate(Event.t(), map() | nil) :: map() | nil
  def revalidate(%Event{} = event, stored) do
    compact(
      for %Question{id: id} = question <- asked_questions(event),
          value = value(stored, question),
          valid(question, value) == value,
          not health?(question) or stored[id]["question"] == fingerprint(question) do
        {id, stored[id]}
      end
    )
  end

  defp asked_questions(event), do: if(asked?(event), do: event.questions, else: [])

  defp compact(pairs) do
    case Enum.reject(pairs, fn {_, value} -> is_nil(value) end) do
      [] -> nil
      pairs -> Map.new(pairs)
    end
  end

  defp consented(event, %Question{id: id} = question, value, previous) do
    fingerprint = fingerprint(question)

    case previous do
      %{^id => %{"value" => ^value, "question" => ^fingerprint} = kept} ->
        kept

      _ ->
        now = DateTime.utc_now() |> DateTime.truncate(:second)

        %{
          "value" => value,
          "consent_at" => DateTime.to_iso8601(now),
          "consent_version" => @health_consent_version,
          "consent_locale" => Keila.Events.Emails.locale(event),
          "purpose" => to_string(question.health_purpose),
          "question" => fingerprint
        }
    end
  end

  defp valid(_question, value) when not is_binary(value), do: nil
  defp valid(%{kind: :text}, value), do: text(value, @max_answer)
  defp valid(%{kind: :choice, options: options}, value), do: if(value in options, do: value)
  defp valid(%{kind: :yes_no}, value), do: if(value in ["yes", "no"], do: value)

  defp text(value, max) do
    value = value |> String.replace("\0", "") |> String.trim() |> String.slice(0, max)

    case limit_bytes(value, max * 4) do
      "" -> nil
      text -> text
    end
  end

  # One character can hold any number of accents, so bytes are limited too.
  defp limit_bytes(text, max) when byte_size(text) <= max, do: text

  defp limit_bytes(text, max) do
    text
    |> String.codepoints()
    |> Enum.reduce_while("", fn part, acc ->
      if byte_size(acc) + byte_size(part) <= max,
        do: {:cont, acc <> part},
        else: {:halt, acc}
    end)
  end

  @doc """
  The names of the guests, at most as many as come. Accepts a list or a text
  with one name per line.
  """
  @spec clean_names(Event.t(), term(), non_neg_integer()) :: [String.t()] | nil
  def clean_names(%Event{} = event, names, guests) do
    names =
      case names do
        text when is_binary(text) -> String.split(text, ~r/\r\n|\r|\n/)
        list when is_list(list) -> Enum.filter(list, &is_binary/1)
        _ -> []
      end

    names =
      names |> Enum.map(&text(&1, @max_name)) |> Enum.reject(&is_nil/1) |> Enum.take(guests)

    if names != [] and guest_names?(event) and asked?(event), do: names
  end

  @doc "The answers of a participant as `{question, answer}`, in the order of the questions."
  @spec list(Event.t(), map()) :: [{Question.t(), String.t()}]
  def list(%Event{questions: questions}, %{answers: answers}) do
    for question <- questions, value = value(answers, question), do: {question, value}
  end

  @doc """
  How often each answer was given, for choices and yes/no questions, over the
  people who attend or may attend.
  """
  @spec summary(Event.t()) :: [{Question.t(), [{String.t(), pos_integer()}]}]
  def summary(%Event{id: id, questions: questions}) do
    questions = Enum.reject(questions, &(&1.kind == :text))

    answers =
      if questions == [] do
        []
      else
        from(p in Participant,
          where: p.event_id == ^id and not is_nil(p.answers),
          where: p.state in [:accepted, :maybe],
          select: p.answers
        )
        |> Repo.all()
      end

    for question <- questions,
        values = answers |> Enum.map(&value(&1, question)) |> Enum.reject(&is_nil/1),
        values != [] do
      {question, values |> Enum.frequencies() |> Enum.sort()}
    end
  end

  @doc """
  Withdraws the consent for the answers about health of one participant: they
  are erased, the reply stays as it is.
  """
  @spec forget_health(Event.t(), Participant.t()) :: :ok
  def forget_health(%Event{} = event, %Participant{id: id}) do
    ids = for q <- event.questions, health?(q), do: q.id
    remove_keys(from(p in Participant, where: p.id == ^id), ids)
  end

  @doc """
  Erases the answers to the given questions of all participants of an event and
  of the registrations that wait for confirmation.
  """
  @spec forget(Event.t(), [String.t()]) :: :ok
  def forget(%Event{id: event_id}, question_ids) do
    remove_keys(from(p in Participant, where: p.event_id == ^event_id), question_ids)
    remove_keys(from(r in Registration, where: r.event_id == ^event_id), question_ids)
  end

  @doc "Erases the guest names of an event that no longer asks for them."
  @spec forget_guest_names(Event.t()) :: :ok
  def forget_guest_names(%Event{id: event_id}) do
    for schema <- [Participant, Registration] do
      from(x in schema, where: x.event_id == ^event_id and not is_nil(x.guest_names))
      |> Repo.update_all(set: [guest_names: nil])
    end

    :ok
  end

  defp remove_keys(_query, []), do: :ok

  defp remove_keys(query, keys) do
    query
    |> where([p], not is_nil(p.answers))
    |> update([p],
      set: [answers: fragment("nullif(? - ?::text[], '{}'::jsonb)", p.answers, ^keys)]
    )
    |> Repo.update_all([])

    :ok
  end

  @doc """
  Erases answers about health #{@health_days} days after an event, and all
  answers and guest names when the retention period of the project has passed.
  Returns the number of participants concerned.
  """
  @spec erase_expired(DateTime.t()) :: non_neg_integer()
  def erase_expired(now \\ DateTime.utc_now()) do
    from(p in Participant,
      join: e in Event,
      on: e.id == p.event_id,
      where: not is_nil(p.answers) or not is_nil(p.guest_names),
      where: coalesce(e.ends_at, e.starts_at) < ^DateTime.add(now, -@health_days * 86_400),
      distinct: true,
      select: e
    )
    |> Repo.all()
    |> Enum.reduce(0, fn event, total -> total + erase_event(event, now) end)
  end

  defp erase_event(%Event{} = event, now) do
    months = Privacy.retention_months(event.project_id)
    ended = event.ends_at || event.starts_at

    query =
      from(p in Participant,
        where: p.event_id == ^event.id,
        where: not is_nil(p.answers) or not is_nil(p.guest_names)
      )

    if DateTime.compare(now, Registrations.add_months(ended, months)) == :gt do
      {count, _} = Repo.update_all(query, set: [answers: nil, guest_names: nil])
      count
    else
      ids = for q <- event.questions, health?(q), do: q.id
      affected = where(query, [p], fragment("jsonb_exists_any(?, ?::text[])", p.answers, ^ids))
      count = Repo.aggregate(affected, :count)
      remove_keys(affected, ids)
      count
    end
  end
end
