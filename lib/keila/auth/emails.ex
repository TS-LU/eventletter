defmodule Keila.Auth.Emails do
  # FIXME Don't depend on Web App here
  use KeilaWeb.Gettext
  import Swoosh.Email

  @token_placeholder "__KEILA_TOKEN__"

  @spec send!(atom(), map()) :: term() | no_return()
  def send!(email, params) do
    {token_params, params} = Map.pop(params, :token_params)
    params = maybe_put_token(params, token_params)

    email
    |> build(params)
    |> put_system_from()
    |> Keila.Mailer.deliver!(config())
  end

  defp maybe_put_token(params, nil), do: params

  defp maybe_put_token(params, token_params) do
    {:ok, token} = Keila.Auth.create_token(token_params)

    %{params | url: String.replace(params.url, @token_placeholder, token.key)}
  end

  @spec send_later(atom(), map()) :: Oban.Job.t()
  def send_later(email, params) do
    {url_fn, params} = Map.pop(params, :url_fn)
    {token_params, params} = Map.pop(params, :token_params)
    url = if url_fn, do: url_fn.(@token_placeholder)

    %{
      "email" => email,
      "locale" => Gettext.get_locale(),
      "params" => params |> Map.put(:url, url) |> serialize_params(),
      "token_params" => token_params
    }
    |> Keila.Auth.SystemMailerWorker.new()
    |> Oban.insert!()
  end

  defp serialize_params(params), do: Map.new(params, &serialize_param/1)

  defp serialize_param({:user, user}), do: {"user_id", user.id}
  defp serialize_param({key, value}), do: {Atom.to_string(key), value}

  # Eventletter: the display name is the name of the instance (default EventLetter).
  defp put_system_from(email) do
    from(email, {Keila.SystemMail.name(), system_from_email()})
  end

  # Eventletter: the texts are in the `eventletter` domain and the layout is in
  # `Keila.SystemMail`; the name of the instance is not part of the texts.
  @spec build(:activate, %{url: String.t(), user: Keila.Auth.User.t()}) :: term() | no_return()
  def build(:activate, %{user: user, url: url}) do
    new()
    |> subject(dgettext("eventletter", "Confirm your account"))
    |> to(user.email)
    |> Keila.SystemMail.put_bodies(%{
      heading: dgettext("eventletter", "Confirm your account"),
      paragraphs: [
        dgettext("eventletter", "Confirm your email address to activate your account.")
      ],
      action: {dgettext("eventletter", "Confirm account"), url},
      note: dgettext("eventletter", "If you didn’t create an account, ignore this email."),
      preheader: dgettext("eventletter", "Confirm your email address to get started.")
    })
  end

  @spec build(:update_email, %{url: String.t(), user: Keila.Auth.User.t(), email: String.t()}) ::
          term() | no_return()
  def build(:update_email, %{user: _user, url: url, email: email}) do
    new()
    |> subject(dgettext("eventletter", "Confirm your new email address"))
    |> to(email)
    |> Keila.SystemMail.put_bodies(%{
      heading: dgettext("eventletter", "Confirm your new email address"),
      paragraphs: [
        dgettext("eventletter", "Confirm this address to use it for your account.")
      ],
      action: {dgettext("eventletter", "Confirm email address"), url},
      note: dgettext("eventletter", "If you didn’t request this change, ignore this email."),
      preheader: dgettext("eventletter", "Confirm the new address for your account.")
    })
  end

  @spec build(:password_reset_link, %{url: String.t(), user: Keila.Auth.User.t()}) ::
          term() | no_return()
  def build(:password_reset_link, %{user: user, url: url}) do
    new()
    |> subject(dgettext("eventletter", "Reset your password"))
    |> to(user.email)
    |> Keila.SystemMail.put_bodies(%{
      heading: dgettext("eventletter", "Reset your password"),
      paragraphs: [dgettext("eventletter", "Choose a new password for your account.")],
      action: {dgettext("eventletter", "Choose new password"), url},
      note: dgettext("eventletter", "If you didn’t request a password reset, ignore this email."),
      preheader: dgettext("eventletter", "Choose a new password for your account.")
    })
  end

  @spec build(:login_link, %{url: String.t(), user: Keila.Auth.User.t()}) :: term() | no_return()
  def build(:login_link, %{user: user, url: url}) do
    new()
    |> subject(dgettext("eventletter", "Your sign-in link"))
    |> to(user.email)
    |> Keila.SystemMail.put_bodies(%{
      heading: dgettext("eventletter", "Sign in to your account"),
      paragraphs: [dgettext("eventletter", "Use this one-time link to sign in.")],
      action: {dgettext("eventletter", "Sign in"), url},
      note:
        dgettext("eventletter", "If you didn’t request this sign-in link, ignore this email."),
      preheader: dgettext("eventletter", "Sign in with your one-time link.")
    })
  end

  @spec build(:verify_sender_from_email, %{url: String.t(), email: String.t()}) ::
          term() | no_return()
  def build(:verify_sender_from_email, %{email: email, url: url}) do
    new()
    |> subject(dgettext("eventletter", "Confirm your sender address"))
    |> to(email)
    |> Keila.SystemMail.put_bodies(%{
      heading: dgettext("eventletter", "Confirm your sender address"),
      paragraphs: [
        dgettext(
          "eventletter",
          "This address was entered as a sender address. Confirm it only if you requested this."
        )
      ],
      action: {dgettext("eventletter", "Confirm sender"), url},
      note:
        dgettext(
          "eventletter",
          "If you didn’t request this verification, don’t click the link. Ignore this email."
        ),
      preheader: dgettext("eventletter", "Confirm this sender address only if you requested it.")
    })
  end

  defp config() do
    Application.get_env(:keila, __MODULE__, [])
  end

  defp system_from_email() do
    config() |> Keyword.fetch!(:from_email)
  end
end
