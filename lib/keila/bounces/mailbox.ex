defmodule Keila.Bounces.Mailbox do
  @moduledoc "How far a bounce mailbox has been read."
  use Ecto.Schema

  @primary_key {:key, :string, autogenerate: false}
  schema "bounce_mailboxes" do
    field(:uid_validity, :integer)
    field(:last_uid, :integer)
    timestamps()
  end
end
