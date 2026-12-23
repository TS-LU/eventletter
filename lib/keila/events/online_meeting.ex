defmodule Keila.Events.OnlineMeeting do
  @moduledoc """
  The link to an online meeting of an event or a poll. Only complete
  `https://` links are stored, without a user name or password in front of
  the host. The link is taken as entered: EventLetter does not open it.
  """
  import Ecto.Changeset

  @field :online_meeting_url
  @max_length 2000
  # Characters that do not belong into a link: white space, control and
  # invisible format characters, and what a browser may read differently.
  @forbidden ~r/[\s\p{C}\\<>"]/u
  # A page keeps the link for a while after the end: meetings run over, and who
  # drops out needs it again.
  @hours_after_end 2

  @doc "Trims and checks the link in `changeset`. An empty link is allowed."
  @spec validate(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate(changeset) do
    changeset
    |> update_change(@field, &trim/1)
    |> validate_length(@field, max: @max_length)
    |> validate_change(@field, fn @field, url ->
      if valid?(url),
        do: [],
        else: [{@field, "must be a complete link that starts with https://"}]
    end)
  end

  @doc "Whether `url` is a link that can be stored."
  @spec valid?(term()) :: boolean()
  def valid?(url) when is_binary(url) do
    String.valid?(url) and not Regex.match?(@forbidden, url) and https?(URI.parse(url))
  end

  def valid?(_url), do: false

  @doc "A meeting that ended before this moment no longer has its link on a page."
  @spec cutoff(DateTime.t()) :: DateTime.t()
  def cutoff(now \\ DateTime.utc_now()),
    do: DateTime.add(now, -@hours_after_end * 3600, :second)

  defp https?(%URI{scheme: "https", userinfo: nil, host: host}) when is_binary(host),
    do: host != ""

  defp https?(_uri), do: false

  defp trim(nil), do: nil

  # An entry of white space only clears the field.
  defp trim(url) do
    case String.trim(url) do
      "" -> nil
      url -> url
    end
  end
end
