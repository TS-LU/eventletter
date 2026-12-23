defmodule Keila.Repo.Migrations.AddPublicKeys do
  use Ecto.Migration

  # The public pages of forms, sent campaigns and events get an address with a
  # random key. What exists already keeps its address with the id
  # (`id_address`), which can be switched off per entry.
  @tables [:contacts_forms, :mailings_campaigns, :events_events]

  def change do
    for name <- @tables do
      alter table(name) do
        add :public_key, :text,
          null: false,
          default: fragment("replace(gen_random_uuid()::text, '-', '')")

        add :id_address, :boolean
      end

      create unique_index(name, [:public_key])

      execute("UPDATE #{name} SET id_address = true", "")
    end
  end
end
