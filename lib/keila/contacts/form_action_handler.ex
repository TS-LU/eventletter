defmodule Keila.Contacts.FormActionHandler do
  @moduledoc """
  Module to handle the submission for a Form.
  """

  use Keila.Repo
  alias Keila.Contacts
  alias Keila.Contacts.Contact
  alias Keila.Contacts.EctoStringMap
  alias Keila.Contacts.FormParams
  alias Keila.Mailings.DoubleOptInMessage
  alias Keila.Mailings.WelcomeMessage

  @doc """
  Creates a new Contact within the given Project with dynamic casts and
  validations based on the given form.

  If the Form settings specify that Double Opt-in is required for form contacts,
  creates a `FormParams` entity instead and sends the opt-in email.

  ## Options:
  - `:changeset_transform` - function to transform the changeset before
    `Repo.insert/1` is called. This is primarily used to add CAPTCHA checking
    from the controller layer
  - `:keep_existing` - for submissions from the public without double opt-in:
    a contact that already exists only gets its empty fields filled, one that
    unsubscribed stays unsubscribed, and the returned contact holds only what
    was submitted
  """
  @spec perform_form_action(Form.t(), map()) ::
          {:ok, Contact.t() | FormParams.t()} | {:error, Changeset.t(Contact.t())}
  def perform_form_action(form, params, opts \\ []) do
    changeset_transform = Keyword.get(opts, :changeset_transform, & &1)

    existing = maybe_get_existing_contact(form, params)
    # Eventletter: nothing proves that the address belongs to the sender
    keep? =
      Keyword.get(opts, :keep_existing, false) and not is_nil(existing.id) and
        not form.settings.double_opt_in_required

    existing
    |> Contact.changeset_from_form(params, form)
    |> EctoStringMap.finalize_string_map(:data)
    |> then(&if keep?, do: keep_existing_values(&1), else: &1)
    |> changeset_transform.()
    |> Repo.insert_or_update()
    |> case do
      {:ok, contact} ->
        # Eventletter: no email to somebody who unsubscribed
        unless keep? and contact.status == :unsubscribed,
          do: maybe_send_welcome_email(contact, form)

        {:ok, if(keep?, do: submitted_contact(contact, params, form), else: contact)}

      {:error, changeset = %{errors: [double_opt_in: {"HMAC missing", _}]}} ->
        create_form_params_from_changeset(form, changeset)

      {:error, changeset} ->
        {:error, postprocess_error_changeset(changeset, params, form)}
    end
  end

  # Eventletter: only empty fields of an existing contact are filled, and
  # somebody who unsubscribed stays unsubscribed
  defp keep_existing_values(changeset) do
    contact = changeset.data

    changeset =
      if contact.status == :unsubscribed,
        do: delete_change(changeset, :status),
        else: changeset

    changeset =
      Enum.reduce([:email, :external_id, :first_name, :last_name], changeset, fn field, acc ->
        if Map.get(contact, field) in [nil, ""], do: acc, else: delete_change(acc, field)
      end)

    case get_change(changeset, :data) do
      data when is_map(data) and not is_struct(data) ->
        stored = Map.reject(contact.data || %{}, fn {_key, value} -> value in [nil, "", []] end)
        put_change(changeset, :data, Map.merge(data, stored))

      _ ->
        changeset
    end
  end

  # Eventletter: the redirect address can hold contact values, so a stranger
  # gets back only what they sent themselves
  defp submitted_contact(contact, params, form) do
    submitted =
      %Contact{}
      |> Contact.changeset_from_form(params, form)
      |> EctoStringMap.finalize_string_map(:data)
      |> apply_changes()

    %{submitted | id: contact.id, email: contact.email, project_id: contact.project_id}
  end

  defp maybe_get_existing_contact(form, params) do
    email = params["email"] || params[:email]

    (email && Contacts.get_project_contact_by_email(form.project_id, email)) || %Contact{}
  end

  defp create_form_params_from_changeset(form, changeset = %{errors: [double_opt_in: _]}) do
    changeset =
      %{changeset | valid?: true, errors: []}
      |> EctoStringMap.finalize_string_map(:data)

    attrs = changeset.changes |> Map.put(:email, get_field(changeset, :email))
    {:ok, form_params} = Contacts.create_form_params(form.id, attrs)

    DoubleOptInMessage.deliver(form_params.id)

    {:ok, form_params}
  end

  # The error page shows what was sent, never what is stored: the changeset is
  # built anew from the parameters, with the errors of the failed one.
  defp postprocess_error_changeset(changeset, params, form) do
    sent =
      %Contact{}
      |> Contact.changeset_from_form(params, form)
      |> EctoStringMap.finalize_string_map(:data)

    %{sent | errors: changeset.errors, valid?: false, action: :insert}
  end

  defp maybe_send_welcome_email(contact, form) do
    if form.settings.welcome_enabled && form.sender_id do
      WelcomeMessage.deliver(contact.id, form.id)
    end
  end
end
