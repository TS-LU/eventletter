defmodule Keila.Repo.Migrations.PollsAddKinds do
  use Ecto.Migration

  # Kinds of polls (ADR 0029): votes, choices and helper lists next to date
  # polls, with a limit of places per option. Only columns of EventLetter's own
  # tables change.

  def change do
    alter table("polls") do
      add :kind, :integer, null: false, default: 0
      add :max_choices, :integer
      add :results_hidden, :boolean, null: false, default: false
    end

    alter table("poll_options") do
      add :label, :string
      add :capacity, :integer
      modify :starts_at, :utc_datetime, null: true, from: {:utc_datetime, null: false}
    end
  end
end
