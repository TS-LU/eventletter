defmodule Keila.Mailings.Campaign.Settings do
  use Ecto.Schema
  import Ecto.Changeset

  embedded_schema do
    field(:type, Ecto.Enum, values: [:text, :markdown, :block, :mjml, :html])
    field(:enable_wysiwyg, :boolean, default: true)
    field(:do_not_track, :boolean, default: false)
    # Eventletter: empty means as the project says, a campaign can only be
    # stricter (`Keila.Tracking.Level`)
    field(:tracking, Ecto.Enum, values: [:off, :counted, :personal])
    # Eventletter: campaign files downloadable on the archive page (ADR 0005)
    field(:archive_attachments, :boolean, default: false)
  end

  def changeset(struct \\ %__MODULE__{}, params) do
    struct
    |> cast(params, [:type, :enable_wysiwyg, :do_not_track, :tracking, :archive_attachments])
  end
end
