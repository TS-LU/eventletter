defmodule Keila.Polls.NoticeMark do
  @moduledoc """
  Marks an anonymous poll or an open date poll with answers that the organisers
  have not been told about yet. Named polls mark the participant instead (see
  `Keila.Polls.OrganizerNotice`). A mark on the participant of an anonymous
  poll would say who answered since the last email. An open poll has no
  participants.
  """
  use Ecto.Schema

  @primary_key false
  schema "poll_notice_marks" do
    field(:poll_id, Keila.Polls.Poll.Id, primary_key: true)
  end
end
