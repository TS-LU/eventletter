defmodule Keila.Polls.CalendarTimes do
  @moduledoc """
  Keeps the times of a calendar file (RFC 5545) and drops everything else while
  the file is still arriving: titles, places, notes, names and addresses never
  get past the piece they came in.

  Use `collector/1` with `Keila.SafeFetch.get/3`. The result is a list of
  entries. An entry has its properties as `{name, params, value}` and the time
  zone of its calendar, if one is given. `readable?` is false when a property
  about times was damaged or too long, or when the calendar has free and busy
  times apart from its entries. The identifier of an entry often contains
  an address, so only its hash is kept.
  """

  defmodule Entry do
    @moduledoc false
    defstruct properties: [], zone: nil, readable?: true
  end

  defstruct buffer: "",
            line: nil,
            skip_line?: false,
            started?: false,
            path: [],
            entry: nil,
            zone: nil,
            calendar: [],
            entries: [],
            count: 0,
            free_busy?: false

  @times ~w(DTSTART DTEND DURATION RRULE RDATE EXDATE RECURRENCE-ID STATUS TRANSP
            X-MICROSOFT-CDO-BUSYSTATUS)
  @params ~w(TZID VALUE RANGE)

  # One property over all of its folded lines
  @max_property_bytes 65_536
  @max_entries 20_000
  # A name that no time zone has. Without a zone, the one of the poll would count.
  @unknown_zone "?"

  @type property :: {name :: String.t(), params :: %{String.t() => String.t()}, String.t()}

  @doc """
  What `Keila.SafeFetch.get/3` needs. `then` gets the entries and makes the
  result, so that the times don't leave the process of the fetch either.
  """
  def collector(then \\ &{:ok, &1}) do
    {%__MODULE__{}, &step/2,
     fn state -> with({:ok, entries} <- finish(state), do: then.(entries)) end}
  end

  @doc false
  def step(data, %__MODULE__{} = state) do
    {lines, [rest]} = (state.buffer <> data) |> :binary.split("\n", [:global]) |> Enum.split(-1)

    with {:cont, state} <- add_lines(lines, state) do
      cond do
        byte_size(rest) <= @max_property_bytes ->
          {:cont, %{state | buffer: :binary.copy(rest)}}

        state.skip_line? ->
          {:cont, %{state | buffer: ""}}

        # A line without an end can't grow without a limit.
        true ->
          with {:cont, state} <- cut_off(rest, state) do
            {:cont, %{state | buffer: "", skip_line?: true}}
          end
      end
    end
  end

  @doc false
  def finish(%__MODULE__{} = state) do
    with {:cont, state} <- add_lines([state.buffer], state),
         {:cont, state} <- end_property(state) do
      cond do
        not state.started? or state.path != [] -> {:error, :not_a_calendar}
        state.entries == [] and state.free_busy? -> {:error, :not_a_calendar}
        # Its times are not read, so the entries alone don't say what is free.
        state.free_busy? -> {:ok, [%Entry{readable?: false} | Enum.reverse(state.entries)]}
        true -> {:ok, Enum.reverse(state.entries)}
      end
    end
  end

  defp add_lines(lines, state) do
    Enum.reduce_while(lines, {:cont, state}, fn line, {:cont, state} ->
      case add_line(String.trim_trailing(line, "\r"), state) do
        {:cont, state} -> {:cont, {:cont, state}}
        error -> {:halt, error}
      end
    end)
  end

  # The rest of a line that was too long
  defp add_line(_line, %{skip_line?: true} = state), do: {:cont, %{state | skip_line?: false}}

  # A folded line belongs to the property before it.
  defp add_line(<<space, rest::binary>>, state) when space in [?\s, ?\t] do
    cond do
      is_nil(state.line) -> {:cont, state}
      byte_size(state.line) + byte_size(rest) > @max_property_bytes -> {:cont, damaged(state)}
      true -> {:cont, %{state | line: state.line <> rest}}
    end
  end

  defp add_line(line, state) do
    with {:cont, state} <- end_property(state), do: start_property(line, state)
  end

  defp start_property("", state), do: {:cont, state}

  defp start_property(line, %{started?: false} = state) do
    line = String.replace_prefix(line, "\uFEFF", "")

    if name(line) == "BEGIN" and component(line) == "VCALENDAR" do
      {:cont, %{state | started?: true, path: ["VCALENDAR"]}}
    else
      {:error, :not_a_calendar}
    end
  end

  defp start_property(line, state) do
    if wanted?(name(line), state),
      do: {:cont, %{state | line: :binary.copy(line)}},
      else: {:cont, state}
  end

  defp wanted?(name, _state) when name in ["BEGIN", "END"], do: true
  defp wanted?("X-WR-TIMEZONE", %{path: ["VCALENDAR"]}), do: true
  defp wanted?(name, %{path: ["VEVENT" | _]}), do: name == "UID" or name in @times
  defp wanted?(_name, _state), do: false

  defp end_property(%{line: nil} = state), do: {:cont, state}

  defp end_property(%{line: line} = state) do
    state = %{state | line: nil}

    case name(line) do
      "BEGIN" -> begin_component(component(line), state)
      "END" -> end_component(component(line), state)
      "X-WR-TIMEZONE" -> {:cont, %{state | zone: zone(line)}}
      "UID" -> {:cont, put_property(state, {"UID", %{}, hash(line)})}
      name -> {:cont, read_property(name, line, state)}
    end
  end

  # Whatever is inside an unknown part, such as a reminder, is dropped: only the
  # part itself is remembered, to find its end.
  defp begin_component("VEVENT", %{path: ["VCALENDAR"]} = state) do
    if state.count < @max_entries do
      {:cont, %{state | path: ["VEVENT", "VCALENDAR"], entry: %Entry{}, count: state.count + 1}}
    else
      {:error, :too_large}
    end
  end

  defp begin_component("VCALENDAR", %{path: []} = state) do
    {:cont, %{state | path: ["VCALENDAR"]}}
  end

  # Real files are never nested this deep.
  defp begin_component(_name, %{path: path}) when length(path) > 8, do: {:error, :not_a_calendar}

  defp begin_component(name, state) do
    {:cont,
     %{state | path: [name | state.path], free_busy?: state.free_busy? or name == "VFREEBUSY"}}
  end

  defp end_component("VEVENT", %{path: ["VEVENT", "VCALENDAR"], entry: entry} = state) do
    entry = %{entry | properties: Enum.reverse(entry.properties)}
    {:cont, %{state | path: ["VCALENDAR"], entry: nil, calendar: [entry | state.calendar]}}
  end

  # The time zone of the calendar can stand after the first entry.
  defp end_component("VCALENDAR", %{path: ["VCALENDAR"]} = state) do
    entries = Enum.map(state.calendar, &%{&1 | zone: state.zone})
    {:cont, %{state | path: [], calendar: [], zone: nil, entries: entries ++ state.entries}}
  end

  defp end_component(name, %{path: [name | path]} = state), do: {:cont, %{state | path: path}}
  defp end_component(_name, _state), do: {:error, :not_a_calendar}

  defp read_property(name, line, state) do
    with {:ok, params, value} <- split(line),
         # Times, rules and states need no other characters.
         true <- value =~ ~r/\A[A-Za-z0-9+\-:;,=\/]*\z/ do
      put_property(state, {name, params, String.upcase(value, :ascii)})
    else
      _ -> damaged(state)
    end
  end

  defp put_property(%{entry: entry} = state, property) do
    %{state | entry: %{entry | properties: [property | entry.properties]}}
  end

  # Outside an entry only the time zone of the calendar is wanted.
  defp damaged(%{entry: nil} = state), do: %{state | line: nil, zone: @unknown_zone}
  defp damaged(state), do: %{state | line: nil, entry: %{state.entry | readable?: false}}

  # The start of a line that is too long. It is damaged if the property is
  # wanted, and simply left out otherwise.
  defp cut_off(<<space, _::binary>>, state) when space in [?\s, ?\t] do
    {:cont, if(state.line, do: damaged(state), else: state)}
  end

  defp cut_off(rest, state) do
    with {:cont, state} <- end_property(state) do
      cond do
        not state.started? -> {:error, :not_a_calendar}
        wanted?(name(rest), state) -> {:cont, damaged(state)}
        true -> {:cont, state}
      end
    end
  end

  defp name(line) do
    line |> :binary.split([":", ";"]) |> hd() |> String.upcase(:ascii)
  end

  defp component(line) do
    case :binary.split(line, ":") do
      [_, name] -> name |> String.trim() |> String.upcase(:ascii) |> binary_slice(0, 40)
      _ -> "?"
    end
  end

  defp zone(line) do
    with {:ok, _params, value} <- split(line), true <- zone_name?(value) do
      value
    else
      _ -> @unknown_zone
    end
  end

  defp zone_name?(value) do
    byte_size(value) in 1..100 and String.valid?(value) and String.printable?(value) and
      not String.contains?(value, ["\"", "\n", "\\"])
  end

  defp hash(line), do: :crypto.hash(:sha256, line) |> Base.encode16()

  # NAME;PARAM=value;PARAM="quoted: value":VALUE
  defp split(line) do
    with [_, params, value] <-
           Regex.run(~r/\A[^:;]+((?:;[^=:;]+=(?:"[^"]*"|[^":;]*))*):(.*)\z/s, line) do
      params =
        for [_, name, value] <- Regex.scan(~r/;([^=:;]+)=("[^"]*"|[^":;]*)/, params),
            name = String.upcase(name, :ascii),
            name in @params,
            into: %{},
            do: {name, String.trim(value, "\"")}

      if params |> Map.values() |> Enum.all?(&zone_name?/1),
        do: {:ok, params, value},
        else: :error
    else
      _ -> :error
    end
  end
end
