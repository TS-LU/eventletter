defmodule KeilaWeb.PublicFormController do
  use KeilaWeb, :controller
  require Logger
  alias Keila.{Contacts, Mailings, Tracking}
  alias Keila.Contacts.Contact
  alias Keila.Contacts.FormParams
  import Ecto.Changeset
  import Keila.Mailings.Renderer.LiquidRenderer, only: [render_liquid: 2, process_assigns: 1]

  plug :fetch when action in [:show, :submit]
  plug :check_signature when action in [:double_opt_in, :cancel_double_opt_in]
  plug :fetch_form_params when action in [:double_opt_in, :cancel_double_opt_in]

  plug :maybe_put_protect_from_forgery
       when action in [:show, :submit, :double_opt_in, :cancel_double_opt_in]

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, params) do
    form = conn.assigns.form
    changeset = Keila.Contacts.Contact.changeset_from_form(params, form)

    render_form(conn, changeset, form)
  end

  # Eventletter: a visitor can send a limited number of forms per hour
  plug :rate_limit when action == :submit
  plug :check_honeypot when action == :submit
  @spec submit(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def submit(conn, params) do
    form = conn.assigns.form
    contact_params = params["contact"] || %{}

    opts =
      if form.settings.captcha_required,
        do: [changeset_transform: check_captcha_changeset_transform(params)],
        else: []

    # Eventletter: a stranger does not overwrite what is stored
    opts = [{:keep_existing, true} | opts]

    case Contacts.perform_form_action(form, contact_params, opts) do
      {:ok, contact = %Contact{}} ->
        # Eventletter: only note a captcha that was really shown
        captcha? = form.settings.captcha_required and KeilaWeb.Captcha.enabled?()
        data = if captcha?, do: %{"captcha" => true}, else: %{}
        # Eventletter: somebody who unsubscribed did not subscribe again
        unless Contacts.get_contact(contact.id).status == :unsubscribed,
          do: Tracking.log_event("subscribe", contact.id, data)

        conn
        |> assign(:contact, contact)
        |> render_success_or_redirect()

      {:ok, form_params = %FormParams{}} ->
        conn
        |> assign(:email, form_params.params[:email])
        |> render_double_opt_in_required_or_redirect()

      {:error, changeset} ->
        render_form(conn, 400, changeset, form)
    end
  end

  defp check_captcha_changeset_transform(params) do
    fn changeset ->
      captcha_response = KeilaWeb.Captcha.get_captcha_response(params)

      if KeilaWeb.Captcha.captcha_valid?(captcha_response) do
        changeset
      else
        changeset
        |> add_error(:captcha, dgettext("auth", "Please complete the captcha."))
      end
    end
  end

  defp render_form(conn, status \\ 200, changeset, form) do
    conn
    |> put_status(status)
    |> put_meta(:title, form.name)
    |> assign(:changeset, changeset)
    |> assign(:mode, :full)
    |> render("show.html")
  end

  def double_opt_in(conn, %{"hmac" => hmac}) do
    form = conn.assigns.form
    form_params = conn.assigns.form_params

    # Eventletter: a link never signs somebody up or off by itself
    if conn.method != "POST" do
      conn
      |> assign(:form, form)
      |> assign(:confirmation_message, gettext("Confirming ..."))
      |> assign(:confirmation_action_message, gettext("Please confirm your subscription."))
      |> assign(:confirmation_action_cta, gettext("Confirm Subscription"))
      |> put_meta(:title, gettext("Confirming ..."))
      |> render_confirmation()
    else
      # Eventletter: without the right signature nothing of the request is shown
      if Contacts.valid_double_opt_in_hmac?(hmac, form.id, form_params.id),
        do: perform_double_opt_in(conn, form, form_params, hmac),
        else: render_failure_or_redirect(conn)
    end
  end

  defp perform_double_opt_in(conn, form, form_params, hmac) do
    params =
      form_params.params
      |> Map.put("form_params_id", form_params.id)
      |> Map.put("double_opt_in_hmac", hmac)

    # Eventletter: one request confirms once, so it is taken in the same
    # transaction and stays when the confirmation fails
    result =
      Keila.Repo.transaction(fn ->
        with %FormParams{} <- Contacts.get_and_delete_form_params(form_params.id),
             {:ok, result} <- Contacts.perform_form_action(form, params) do
          result
        else
          nil -> Keila.Repo.rollback(:used)
          {:error, changeset} -> Keila.Repo.rollback(changeset)
        end
      end)

    case result do
      {:ok, contact = %Contact{}} ->
        data = %{"double_opt_in" => true}
        Tracking.log_event("subscribe", contact.id, data)

        conn
        |> assign(:contact, contact)
        |> render_success_or_redirect()

      {:ok, form_params = %FormParams{}} ->
        conn
        |> assign(:email, form_params.params[:email])
        |> render_double_opt_in_required_or_redirect()

      {:error, :used} ->
        render_failure_or_redirect(conn)

      {:error, changeset} ->
        render_form(conn, 400, changeset, form)
    end
  end

  defp render_success_or_redirect(conn) do
    case conn.assigns.form.settings.success_url do
      url when url not in [nil, ""] ->
        processed_url = process_redirect_url(url, conn.assigns.contact)

        # Eventletter: a value of the contact must not turn the address into
        # something else
        if Keila.Contacts.Form.Settings.web_address?(processed_url),
          do: redirect(conn, external: processed_url),
          else: render(conn, "success.html")

      _other ->
        render(conn, "success.html")
    end
  end

  defp process_redirect_url(url, contact) do
    case render_liquid(url, %{"contact" => process_assigns(contact)}) do
      {:ok, url} -> url
      _other -> url
    end
  end

  defp render_double_opt_in_required_or_redirect(conn) do
    case conn.assigns.form.settings.double_opt_in_url do
      url when url not in [nil, ""] ->
        if Keila.Contacts.Form.Settings.web_address?(url),
          do: redirect(conn, external: url),
          else: render(conn, "double_opt_in_required.html")

      _other ->
        render(conn, "double_opt_in_required.html")
    end
  end

  defp render_failure_or_redirect(conn) do
    case conn.assigns.form.settings.failure_url do
      url when url not in [nil, ""] ->
        if Keila.Contacts.Form.Settings.web_address?(url),
          do: redirect(conn, external: url),
          else: render(conn, "double_opt_in_failure.html")

      _other ->
        render(conn, "double_opt_in_failure.html")
    end
  end

  def cancel_double_opt_in(conn, %{"hmac" => hmac}) do
    form = conn.assigns.form
    form_params = conn.assigns.form_params

    # Eventletter: a link never signs somebody up or off by itself
    if conn.method != "POST" do
      conn
      |> assign(:form, form)
      |> assign(:confirmation_message, gettext("Unsubscribing ..."))
      |> assign(
        :confirmation_action_message,
        gettext("Please confirm that you want to unsubscribe.")
      )
      |> assign(:confirmation_action_cta, gettext("Cancel Subscription"))
      |> put_meta(:title, gettext("Unsubscribing ..."))
      |> render_confirmation()
    else
      perform_cancel_double_opt_in(conn, form, form_params, hmac)
    end
  end

  defp perform_cancel_double_opt_in(conn, form, form_params, hmac) do
    if Contacts.valid_double_opt_in_hmac?(hmac, form.id, form_params.id) do
      # Eventletter: the confirmation email goes with the request
      :ok = Contacts.cancel_form_params(form_params.id)

      conn
      |> assign(:form, form)
      |> render("double_opt_in_cancelled.html")
    else
      conn
      |> redirect(to: Routes.public_form_path(conn, :show, Keila.PublicAddress.segment(form)))
    end
  end

  @default_unsubscribe_form %Contacts.Form{settings: %Contacts.Form.Settings{}}
  @spec unsubscribe(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def unsubscribe(conn, %{
        "project_id" => project_id,
        "message_id" => message_id,
        "hmac" => hmac
      }) do
    message = Mailings.get_message(message_id)
    form = Contacts.get_project_forms(project_id) |> List.first() || @default_unsubscribe_form

    # Eventletter: opening the link never unsubscribes, because mail software
    # opens links by itself. A click on the button does, and the one-click POST
    # of mail programs (RFC 8058).
    if conn.method == "GET" do
      unless message && Mailings.valid_unsubscribe_hmac?(project_id, message.id, hmac),
        do: raise(KeilaWeb.NotFoundError)

      conn
      |> assign(:form, form)
      |> assign(:mode, :full)
      |> put_meta(:title, gettext("Unsubscribe"))
      |> render("confirm_unsubscribe.html")
    else
      unsubscribe_from_message(conn, form, project_id, message, hmac)
    end
  end

  defp unsubscribe_from_message(_conn, _form, _project_id, nil, _hmac) do
    raise KeilaWeb.NotFoundError
  end

  defp unsubscribe_from_message(conn, form, project_id, message, hmac) do
    if Mailings.valid_unsubscribe_hmac?(project_id, message.id, hmac) do
      Keila.Mailings.unsubscribe_from_message(message.id)

      conn
      |> assign(:form, form)
      |> assign(:mode, :full)
      |> put_meta(:title, gettext("Unsubscribing ..."))
      |> render("unsubscribe.html")
    else
      raise KeilaWeb.NotFoundError
    end
  end

  defp render_confirmation(conn) do
    conn
    |> assign(:mode, :full)
    |> render("confirm.html")
  end

  defp fetch(conn, _) do
    # Eventletter: by the key or the old address, see `Keila.PublicAddress`
    form_id = Keila.PublicAddress.resolve(Contacts.Form, conn.path_params["id"])

    case form_id && Contacts.get_form(form_id) do
      nil ->
        raise KeilaWeb.NotFoundError

      form ->
        assign(conn, :form, form)
    end
  end

  # Eventletter: without a valid signature these pages open only for forms that
  # may be opened by their id. A used or expired link still has a valid one.
  defp check_signature(conn, _) do
    %{"form_id" => form_id, "form_params_id" => params_id, "hmac" => hmac} = conn.path_params

    if Contacts.valid_double_opt_in_hmac?(hmac, form_id, params_id) or
         Keila.PublicAddress.resolve(Contacts.Form, form_id) != nil,
       do: conn,
       else: raise(KeilaWeb.NotFoundError)
  end

  defp fetch_form_params(conn, _) do
    form = conn.path_params["form_id"] |> Contacts.get_form()
    form_params = conn.path_params["form_params_id"] |> Contacts.get_form_params()

    cond do
      form && form_params ->
        conn |> assign(:form, form) |> assign(:form_params, form_params)

      form ->
        conn |> assign(:form, form) |> render_failure_or_redirect() |> halt()

      true ->
        raise KeilaWeb.NotFoundError
    end
  end

  defp maybe_put_protect_from_forgery(conn, _) do
    form = conn.assigns.form

    if form.settings.csrf_disabled do
      conn
    else
      protect_from_forgery(conn)
    end
  end

  @submits_per_visitor {60, :timer.hours(1)}

  # Only with a known address (`TRUSTED_PROXIES`): otherwise all visitors would
  # share the address of the proxy.
  defp rate_limit(conn, _) do
    {limit, window} =
      :keila
      |> Application.get_env(__MODULE__, [])
      |> Keyword.get(:submits_per_visitor, @submits_per_visitor)

    case KeilaWeb.LoginBrake.client_ip(conn) do
      nil ->
        warn_unknown_address()
        conn

      ip ->
        bucket = "public-form:" <> KeilaWeb.LoginBrake.network(ip)

        case ExRated.check_rate(bucket, window, limit) do
          {:ok, _} ->
            conn

          {:error, _} ->
            conn
            |> put_status(429)
            |> put_meta(:title, conn.assigns.form.name)
            |> assign(:mode, :full)
            |> render("rate_limited.html")
            |> halt()
        end
    end
  end

  # At most once an hour.
  defp warn_unknown_address do
    if match?({:ok, _}, ExRated.check_rate("public-form-no-ip", :timer.hours(1), 1)) do
      Logger.warning(
        "Public forms cannot limit per visitor: the address is unknown. Set TRUSTED_PROXIES."
      )
    end
  end

  defp check_honeypot(conn, _) do
    honeypot_values =
      (conn.params["h"] || %{})
      |> Enum.map(fn {_k, value} -> value end)
      |> Enum.filter(&(is_binary(&1) and &1 != ""))

    if Enum.empty?(honeypot_values) do
      conn
    else
      Logger.debug("Blocked form submission with honeypot fields #{inspect(conn.remote_ip)}")
      :timer.sleep(500)

      conn
      |> assign(:contact, nil)
      |> render_success_or_redirect()
      |> halt()
    end
  end
end
