defmodule Keila.Polls.CalendarCheck do
  @moduledoc """
  The comparison of a date poll with the calendar of an invited person
  (ADR 0038): when it is offered, and a run within the limits of
  `Keila.Polls.CalendarLimit`. The fetch and the comparison are in
  `Keila.Polls.BusyTimes`. Nothing is stored.

  ## Switch

  `config :keila, Keila.Polls.CalendarCheck, enabled: true` switches it on, in
  production with `POLLS_CALENDAR_CHECK=true`. It stays off after an update:
  whoever runs the instance has to inform people about it first.
  """

  alias Keila.ProjectSettings
  alias Keila.Polls.{BusyTimes, CalendarLimit, Open, Participant, Poll}

  @doc "Whether this instance offers the comparison."
  @spec enabled?() :: boolean()
  def enabled?, do: config(:enabled, false) == true

  @doc """
  The settings of the project when the answer page of `poll` offers the
  comparison, otherwise `nil`: a date poll for invited people, in a project
  whose privacy details and privacy policy are entered. The notice and the
  consent name them. Whether the poll still takes answers is up to the caller.
  """
  @spec offer(Poll.t()) :: ProjectSettings.Settings.t() | nil
  def offer(%Poll{kind: :date, options: [_ | _]} = poll) do
    if enabled?() and is_nil(Open.settings(poll)) do
      project = ProjectSettings.get_or_new(poll.project_id)
      if Open.missing_details(project) == [], do: project
    end
  end

  def offer(%Poll{}), do: nil

  @doc """
  Compares the dates of `poll` with the calendar at `url` for `participant`.
  `network` is `nil` when the address of the visitor is unknown. The caller has
  checked that the person has consented.
  """
  @spec compare(Participant.t(), Poll.t(), String.t(), String.t() | nil) ::
          {:ok, BusyTimes.result()} | {:error, Keila.SafeFetch.reason()}
  def compare(%Participant{id: id}, %Poll{} = poll, url, network) do
    # Replaced in tests only, so that they need no server outside.
    fetch = config(:fetch, &BusyTimes.fetch/2)
    CalendarLimit.run(id, network, fn -> fetch.(url, poll) end)
  end

  defp config(key, default),
    do: :keila |> Application.get_env(__MODULE__, []) |> Keyword.get(key, default)
end
