defmodule Keila.Tracking.Level do
  @moduledoc """
  What is measured for one message (Eventletter, privacy by default).

  A project has a level in its settings: `:off` (the default) or `:counted`. A
  campaign can only be stricter than its project.

  `:counted` counts clicks per link without knowing who (`Keila.Tracking.Counting`)
  and applies only to campaigns with at least five recipients.

  `:personal` is not built yet. It comes only with T5, which adds the consent of
  a contact. Until then a campaign set to `:personal` is treated like `:counted`,
  and nothing is measured per person. Mails that were sent before keep working,
  because the routes that answer them stay.
  """

  import Ecto.Query, only: [from: 2]

  @type t :: :off | :counted

  @minimum_recipients 5

  @doc "The level that applies to `message`, sent as part of `campaign`."
  @spec for_message(struct(), struct()) :: t()
  def for_message(campaign, _message) do
    cond do
      Map.get(campaign.settings, :tracking) == :off -> :off
      Map.get(campaign.settings, :do_not_track) == true -> :off
      is_nil(campaign.id) -> :off
      project_level(campaign.project_id) != "counted" -> :off
      not enough_recipients?(campaign.id) -> :off
      true -> :counted
    end
  end

  defp project_level(project_id),
    do: Keila.ProjectSettings.get_or_new(project_id).tracking_level

  defp enough_recipients?(campaign_id) do
    Keila.Repo.exists?(
      from(m in Keila.Mailings.Message,
        where: m.campaign_id == ^campaign_id,
        offset: ^(@minimum_recipients - 1)
      )
    )
  end
end
