defmodule Keila.OpenPollsTestHelper do
  @moduledoc "Open date polls with invented data for tests."

  import Ecto.Query
  alias Keila.{Polls, Repo}
  alias Keila.Polls.{Open, Poll}

  @doc "A project whose settings allow open polls."
  def open_polls_ready!(project) do
    Keila.EventsTestHelper.privacy_ready!(project, %{
      "privacy_url" => "https://example.org/privacy"
    })
  end

  @doc "The time `days` from now, on the full hour."
  def in_days(days, hour \\ 18) do
    DateTime.utc_now(:second)
    |> DateTime.add(days * 86_400, :second)
    |> Map.merge(%{hour: hour, minute: 0, second: 0})
  end

  @doc "A draft with three dates in 10, 11 and 12 days."
  def date_poll!(project, attrs \\ %{}) do
    options = for days <- 10..12, do: %{"starts_at" => in_days(days)}

    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(%{"title" => "Next hike", "options" => options}, attrs)
      )

    poll
  end

  @doc "A running open poll with a sender that ends in five days."
  def open_poll!(project, attrs \\ %{}, settings \\ %{}) do
    sender_id =
      Map.get_lazy(attrs, "sender_id", fn ->
        Keila.Factory.insert!(:mailings_sender, project_id: project.id, config: %{type: "test"}).id
      end)

    defaults = %{"closes_at" => in_days(5), "sender_id" => sender_id}
    poll = date_poll!(project, Map.merge(defaults, attrs))
    {:ok, _} = Open.make_open(poll)
    {:ok, _} = Open.update_settings(poll, settings)
    {:ok, _} = Open.answer_sensitive_question(poll, :no, nil)
    {:ok, poll} = Polls.open_poll(poll)
    Polls.get_poll(poll.id)
  end

  @doc "Stores an answer: `yes` for the first date, `no` for the others."
  def respond!(poll, name \\ "A. B.", attrs \\ %{}) do
    [first | _] = poll.options

    {:ok, response} =
      Open.respond(
        poll,
        Map.merge(%{"name" => name, "answers" => %{to_string(first.id) => "yes"}}, attrs)
      )

    response
  end

  @doc "Moves the end of a poll without any check, for example into the past."
  def set_end!(poll, closes_at) do
    Repo.update_all(from(p in Poll, where: p.id == ^poll.id), set: [closes_at: closes_at])
    Polls.get_poll(poll.id)
  end
end
