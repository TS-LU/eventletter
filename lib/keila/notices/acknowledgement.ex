defmodule Keila.Notices.Acknowledgement do
  @moduledoc """
  One acknowledgement of a notice (ADR 0033): the kind (`"install"` or
  `"terms"`), the version and the hash of the text that was shown, the
  language, who acknowledged it and when.
  """
  use Keila.Schema

  schema "notice_acknowledgements" do
    field(:kind, :string)
    field(:version, :string)
    field(:text_hash, :string)
    field(:locale, :string)
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    field(:user_email, :string)

    timestamps(updated_at: false)
  end
end
