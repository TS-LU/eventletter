defmodule KeilaWeb.TrashView do
  use KeilaWeb, :view

  alias Keila.Trash.Entry

  @doc "Returns the kind for a query parameter, or nil for all kinds."
  @spec kind_param(term()) :: atom() | nil
  def kind_param(value) when is_binary(value) do
    Enum.find(Entry.kinds(), &(Atom.to_string(&1) == value))
  end

  def kind_param(_), do: nil

  @spec kind_label(atom()) :: String.t()
  def kind_label(:contact), do: dgettext("eventletter", "Contact")
  def kind_label(:campaign), do: dgettext("eventletter", "Campaign")
  def kind_label(:event), do: dgettext("eventletter", "Event draft")
  def kind_label(:poll), do: dgettext("eventletter", "Date poll draft")

  @spec kind_filter_label(atom() | nil) :: String.t()
  def kind_filter_label(nil), do: dgettext("eventletter", "All")
  def kind_filter_label(:contact), do: dgettext("eventletter", "Contacts")
  def kind_filter_label(:campaign), do: dgettext("eventletter", "Campaigns")
  def kind_filter_label(:event), do: dgettext("eventletter", "Event drafts")
  def kind_filter_label(:poll), do: dgettext("eventletter", "Date poll drafts")

  @doc "Days until an entry is deleted for good, at least 0."
  @spec days_left(Entry.t(), DateTime.t()) :: non_neg_integer()
  def days_left(%Entry{expires_at: expires_at}, now \\ DateTime.utc_now()) do
    max(0, ceil(DateTime.diff(expires_at, now, :second) / 86_400))
  end

  @spec restore_error_message([atom()]) :: String.t()
  def restore_error_message(errors) do
    cond do
      :email_taken in errors ->
        dgettext(
          "eventletter",
          "A contact with the same email address exists already. Delete or change it first, then restore again."
        )

      :id_taken in errors ->
        dgettext("eventletter", "The item exists already and was not restored a second time.")

      :conflict in errors ->
        dgettext(
          "eventletter",
          "The item could not be restored because it clashes with existing data."
        )

      true ->
        dgettext("eventletter", "The item is no longer in the trash.")
    end
  end
end
