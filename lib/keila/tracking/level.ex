defmodule Keila.Tracking.Level do
  @moduledoc """
  What is measured for one message (Eventletter, privacy by default).

  A campaign has a level in its settings: `:off` (the default), `:counted` or
  `:personal`. The level that applies to a message can be lower than the one of
  the campaign, never higher.

  Counting links without personal data and the consent of a contact are not
  built yet, so every message gets `:off`: no pixel and no rewritten links. Mails
  that were sent before keep working, because the routes that answer them stay.
  """

  @type t :: :off | :counted | :personal

  @doc "The level that applies to `message`, sent as part of `campaign`."
  @spec for_message(struct(), struct()) :: t()
  def for_message(_campaign, _message), do: :off
end
