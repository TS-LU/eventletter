defmodule Keila.Repo.Migrations.NoticeAcknowledgements do
  use Ecto.Migration

  # Which notice was acknowledged, in which version of its text, by whom and
  # when (ADR 0033): the important notes before the first start of an
  # instance, and the terms of use an operator asks for at the registration.
  # The record keeps the email address, so it stays readable when the account
  # is deleted.
  def change do
    create table("notice_acknowledgements") do
      add :kind, :string, null: false
      add :version, :string, null: false
      add :text_hash, :string, null: false
      add :locale, :string, null: false
      add :user_id, references("users", on_delete: :nilify_all)
      add :user_email, :string

      timestamps(updated_at: false)
    end

    create index("notice_acknowledgements", [:kind, :version])
  end
end
