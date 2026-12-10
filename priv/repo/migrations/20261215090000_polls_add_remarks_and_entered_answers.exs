defmodule Keila.Repo.Migrations.PollsAddRemarksAndEnteredAnswers do
  use Ecto.Migration

  # Easier date polls (ADR 0011, step 2): answers entered by an organiser,
  # for example after a phone call, and an optional short remark per person.

  def change do
    alter table("poll_participants") do
      add :entered_by_organiser, :boolean, null: false, default: false
      add :remark, :string, size: 200
    end

    alter table("polls") do
      add :allow_remarks, :boolean, null: false, default: false
    end
  end
end
