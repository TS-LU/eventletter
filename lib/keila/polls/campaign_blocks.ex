defmodule Keila.Polls.CampaignBlocks do
  @moduledoc """
  Polls inserted into newsletters.

  The block itself is ordinary content of the newsletter, written once when it
  is inserted; the renderers know nothing about it. This module remembers which
  poll it was and what it looked like at that moment, so that the send and
  schedule dialogs can say when the text is out of date.

  A newsletter never gets a personal answer link: it goes to people who are not
  invited, it can be forwarded, and whoever has the link answers as its person.
  The block also has no numbers, names or results, so it says nothing about who
  answered what.

  An entry counts only while the title of the poll is still in the newsletter,
  so a block that was deleted causes no warning.
  """
  use Keila.Repo

  alias Keila.Mailings.{BlockText, Campaign}
  alias Keila.Polls.{CampaignBlock, Open, OpenSettings, Poll}

  @typedoc """
  Where people answer. `:invited` is a poll that is answered through personal
  links only; its block has no button. `{:open, url}` is for a page that
  everybody may open.
  """
  @type target :: :invited | {:open, String.t()}
  @type reason :: :deleted | :closed | :draft | :changed

  @snapshot [:title, :location, :time_zone, :closes_at]

  @max_listed 50

  @doc """
  The polls of a project that can be inserted: running ones first, then drafts,
  each by their closing time. Also whether there are more of them.
  """
  @spec insertable(Keila.Projects.Project.id(), DateTime.t()) :: {[Poll.t()], boolean()}
  def insertable(project_id, now \\ DateTime.utc_now()) do
    {polls, rest} =
      from(p in Poll,
        where: p.project_id == ^project_id and p.state in [:draft, :open],
        where: is_nil(p.closes_at) or p.closes_at > ^now,
        order_by: [asc_nulls_last: p.closes_at, desc: p.inserted_at, desc: p.id],
        preload: :options
      )
      |> Repo.all()
      |> Enum.reject(&(&1.options == []))
      |> Enum.sort_by(&(&1.state != :open))
      |> Enum.split(@max_listed)

    {polls, rest != []}
  end

  @doc """
  Where the people who read the newsletter answer this poll: an open poll has its
  public page, any other poll is answered through personal links only.
  """
  @spec target(Poll.t()) :: target()
  def target(%Poll{} = poll) do
    case Open.settings(poll) do
      %OpenSettings{public_key: key} ->
        {:open, KeilaWeb.Router.Helpers.public_open_poll_url(KeilaWeb.Endpoint, :show, key)}

      nil ->
        :invited
    end
  end

  @doc "Remembers the poll as it is now. A later insertion replaces an earlier one."
  @spec record(Campaign.id(), Poll.t()) :: CampaignBlock.t()
  def record(campaign_id, %Poll{} = poll) do
    CampaignBlock
    |> struct!(Map.take(poll, @snapshot))
    |> struct!(campaign_id: campaign_id, poll_id: poll.id, options_digest: digest(poll))
    |> Repo.insert!(
      on_conflict: {:replace, [:options_digest | @snapshot]},
      conflict_target: [:campaign_id, :poll_id]
    )
  end

  @doc "Takes the entries along when a campaign is copied."
  @spec copy(Campaign.t(), Campaign.t()) :: :ok
  def copy(%Campaign{} = from_campaign, %Campaign{} = to_campaign) do
    fields = [:poll_id, :options_digest | @snapshot]

    from(b in CampaignBlock, where: b.campaign_id == ^from_campaign.id)
    |> Repo.all()
    |> Enum.map(&(&1 |> Map.take(fields) |> Map.put(:campaign_id, to_campaign.id)))
    |> then(&Repo.insert_all(CampaignBlock, &1))

    :ok
  end

  @doc "The entries of a campaign with their polls as they are now, `nil` for a deleted one."
  @spec list(Campaign.t()) :: [{CampaignBlock.t(), Poll.t() | nil}]
  def list(%Campaign{id: id, project_id: project_id}) do
    entries =
      from(b in CampaignBlock,
        left_join: p in Poll,
        on: p.id == b.poll_id and p.project_id == ^project_id,
        where: b.campaign_id == ^id,
        order_by: [asc: b.title, asc: b.poll_id],
        select: {b, p}
      )
      |> Repo.all()

    polls =
      entries
      |> Enum.map(&elem(&1, 1))
      |> Enum.reject(&is_nil/1)
      |> Repo.preload(:options)
      |> Map.new(&{&1.id, &1})

    Enum.map(entries, fn {block, poll} -> {block, poll && polls[poll.id]} end)
  end

  @doc """
  Why the text of a block may be wrong, the most important reason first. A
  closing time applies from that time on: it comes with it, the other reasons
  with `nil`.
  """
  @spec reasons(CampaignBlock.t(), Poll.t() | nil) :: [{reason(), DateTime.t() | nil}]
  def reasons(%CampaignBlock{}, nil), do: [{:deleted, nil}]

  def reasons(%CampaignBlock{}, %Poll{state: state}) when state in [:closed, :archived],
    do: [{:closed, nil}]

  def reasons(%CampaignBlock{} = block, %Poll{} = poll) do
    if(poll.closes_at, do: [{:closed, poll.closes_at}], else: []) ++
      if(poll.state == :draft, do: [{:draft, nil}], else: []) ++
      if(outdated?(block, poll), do: [{:changed, nil}], else: [])
  end

  defp outdated?(block, poll),
    do:
      Map.take(block, @snapshot) != Map.take(poll, @snapshot) or
        block.options_digest != digest(poll)

  # What the block says about the options (texts and times, in any order) and,
  # for an open poll, where its button leads: a renewed link makes it outdated
  defp digest(%Poll{options: options} = poll) do
    said =
      options
      |> Enum.map(&{&1.label, &1.starts_at, &1.ends_at, &1.all_day})
      |> Enum.sort()

    said =
      case target(poll) do
        {:open, url} -> {said, url}
        :invited -> said
      end

    :crypto.hash(:sha256, :erlang.term_to_binary(said)) |> Base.encode16(case: :lower)
  end

  @doc "Whether the title of the poll is still in the text of the campaign."
  @spec mentioned?(Campaign.t(), CampaignBlock.t()) :: boolean()
  def mentioned?(%Campaign{} = campaign, %CampaignBlock{} = block),
    do: BlockText.mentioned?(campaign, block.title, nil)
end
