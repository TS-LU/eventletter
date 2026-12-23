defmodule KeilaWeb.PublicOpenPollController do
  @moduledoc """
  Public pages of open date polls: the poll behind its public link and the page
  of one answer behind its personal link. See `Keila.Polls.Open` for the rules
  and `KeilaWeb.OpenPollAccess` for the cookie, the form tokens and the limits.

  Opening a link never changes anything. The page after sending is shown at
  once and not after a redirect: without cookies the personal link would be
  lost. The same form sent again shows the same page and stores nothing.

  The link of the email leads to a question first: is the answer theirs? The
  address was typed by whoever answered, so until then the page shows neither
  the name nor the answers.
  """
  use KeilaWeb, :controller

  alias Keila.Events.Emails
  alias Keila.Polls.{Open, OpenResponse, OpenVote, Vote}
  alias KeilaWeb.{OpenPollAccess, OpenPollNotice, OpenPollPage, PublicLinks}

  @own_actions [:answer, :edit, :change, :confirm_delete, :delete]
  @email_actions [:email, :confirm_email, :report]

  plug :put_headers
  plug :require_enabled
  plug :refuse_in_demo
  plug :fetch_poll when action in [:show, :respond, :privacy]
  plug :fetch_link when action in [:link, :email_link]
  plug :fetch_own when action in @own_actions
  plug :fetch_email when action in @email_actions
  plug :fetch_own_or_email when action == :own_privacy

  # ---------------------------------------------------------------------------
  # The poll
  # ---------------------------------------------------------------------------

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, _params), do: render_poll(conn)

  @spec privacy(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def privacy(conn, _params) do
    if page_state(conn.assigns.poll, conn.assigns.settings) == :unavailable,
      do: render_poll(conn),
      else: render_privacy(conn, poll_path(conn))
  end

  @spec respond(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def respond(conn, params) do
    poll_id = conn.assigns.poll.id
    form = OpenPollAccess.read_form_token(params["form"])

    case form do
      {state, {:new, ^poll_id, link_key}, shown} ->
        conn = put_form(conn, params, link_key, shown)

        # Looked up first: whatever has happened to the poll since, the person
        # gets the personal link again and is not told that nothing was saved.
        # Nothing is stored here, so it does not count as an answer either.
        cond do
          stored_form?(form) -> render_stored(conn, link_key, :already_sent)
          state == :expired -> render_poll(conn, :expired)
          true -> save_new(conn, params, link_key, shown)
        end

      # No token, or one of another poll
      _ ->
        conn |> put_form(params, OpenResponse.new_link_key(), nil) |> render_poll(:expired)
    end
  end

  defp save_new(conn, params, link_key, shown) do
    %{poll: poll, settings: settings} = conn.assigns

    cond do
      page_state(poll, settings) == :unavailable ->
        render_poll(conn, :not_saved)

      # Programs that fill in every field see the usual page, nothing is stored.
      params["extra_details"] not in [nil, ""] ->
        # Without the cookie: its buttons would open an earlier, real answer.
        conn
        |> OpenPollAccess.delete_response()
        |> render_answer(poll, settings, unsaved_response(poll, params, link_key), :saved)

      not OpenPollAccess.within_limits?(conn, :answers, to_string(poll.id)) ->
        render_poll(conn, :too_many)

      true ->
        case Open.respond(poll, new_fields(params), link_key: link_key, shown: shown) do
          {:ok, response} -> render_stored(conn, response, :saved)
          # Sent twice in the same moment
          {:error, :already_sent} -> render_stored(conn, link_key, :already_sent)
          {:error, reason} -> conn |> reload_poll() |> render_poll(reason)
        end
    end
  end

  defp stored_form?({_state, {:new, _poll_id, link_key}, _shown}),
    do: not is_nil(Open.get_by_link_key(link_key))

  defp stored_form?(_form), do: false

  defp render_stored(conn, link_key, message) when is_binary(link_key) do
    case Open.get_by_link_key(link_key) do
      nil -> render_message(conn, 404, :no_answer)
      response -> render_stored(conn, response, message)
    end
  end

  defp render_stored(conn, %OpenResponse{id: id}, message), do: render_by_id(conn, id, message)

  defp render_by_id(conn, id, message) do
    case Open.get_own_response(id) do
      {response, poll, settings} ->
        conn
        |> OpenPollAccess.put_response(id)
        |> assign(:new_answer_path, if(message == :already_sent, do: poll_path(conn)))
        |> render_answer(poll, settings, response, message)

      # Deleted in the same moment
      nil ->
        render_message(conn, 404, :no_answer)
    end
  end

  defp unsaved_response(poll, params, link_key) do
    chosen = chosen_answers(params)

    %OpenResponse{
      name: params |> sent_name() |> String.slice(0, 100),
      link_key: link_key,
      # So that the page says the same about the email as for a stored answer
      email: if(Open.emails?(poll), do: sent_email(params).address, else: nil),
      votes:
        for(
          option <- poll.options,
          do: %OpenVote{
            option_id: option.id,
            answer: Map.get(chosen, to_string(option.id), :no)
          }
        )
    }
  end

  # ---------------------------------------------------------------------------
  # One answer
  # ---------------------------------------------------------------------------

  @spec link(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def link(conn, _params) do
    conn
    |> OpenPollAccess.put_response(conn.assigns.response_id)
    |> redirect(to: Routes.public_open_poll_path(conn, :answer))
  end

  @spec answer(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def answer(conn, _params), do: render_own(conn)

  @spec edit(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def edit(conn, _params), do: render_edit(conn)

  @spec own_privacy(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def own_privacy(conn, _params) do
    back = if OpenPollAccess.email_response_id(conn), do: :email, else: :answer
    render_privacy(conn, Routes.public_open_poll_path(conn, back))
  end

  @spec change(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def change(conn, params) do
    response = conn.assigns.response
    id = response.id

    case OpenPollAccess.read_form_token(params["form"]) do
      {:ok, {:change, ^id}, shown} ->
        conn = put_form(conn, params, nil, shown)

        if OpenPollAccess.within_limits?(conn, :answers, nil) do
          case Open.change_response(response, own_fields(params), shown: shown) do
            {:ok, _response} ->
              conn |> reload_own() |> render_own(:changed)

            {:error, :not_found} ->
              render_message(conn, 404, :no_answer)

            {:error, reason} ->
              conn |> reload_own() |> render_edit(reason)
          end
        else
          render_edit(conn, :too_many)
        end

      {:expired, {:change, ^id}, shown} ->
        conn |> put_form(params, nil, shown) |> render_edit(:expired)

      # The form belongs to another answer
      _ ->
        render_message(conn, 409, :other_answer)
    end
  end

  @spec confirm_delete(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def confirm_delete(conn, _params) do
    render_page(conn, "delete.html",
      form_token: OpenPollAccess.form_token({:delete, conn.assigns.response.id})
    )
  end

  @spec delete(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def delete(conn, params) do
    %{response: %{id: id}, poll: poll} = conn.assigns

    case OpenPollAccess.read_form_token(params["form"]) do
      {:ok, {:delete, ^id}, _shown} ->
        case Open.delete_response(poll, id) do
          :ok ->
            conn |> OpenPollAccess.delete_response() |> render_message(200, :deleted)

          {:error, _reason} ->
            conn |> OpenPollAccess.delete_response() |> render_message(404, :no_answer)
        end

      {:expired, {:delete, ^id}, _shown} ->
        confirm_delete(conn, params)

      _ ->
        render_message(conn, 409, :other_answer)
    end
  end

  # ---------------------------------------------------------------------------
  # The link of the email
  # ---------------------------------------------------------------------------

  @spec email_link(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def email_link(conn, _params) do
    conn
    |> OpenPollAccess.put_email_response(conn.assigns.response_id)
    |> redirect(to: Routes.public_open_poll_path(conn, :email))
  end

  @spec email(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def email(%{assigns: %{response: %{email_confirmed_at: nil} = response}} = conn, _params) do
    render_page(conn, "email.html", form_token: OpenPollAccess.form_token({:email, response.id}))
  end

  # Said once already, so the link opens the answer like the other one
  def email(conn, _params) do
    conn
    |> OpenPollAccess.put_response(conn.assigns.response.id)
    |> redirect(to: Routes.public_open_poll_path(conn, :answer))
  end

  @spec confirm_email(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def confirm_email(conn, params) do
    %{response: %{id: id}, poll: poll} = conn.assigns

    with_email_form(conn, params, fn ->
      case Open.confirm_email(poll, id) do
        :ok -> render_by_id(conn, id, :confirmed)
        {:error, _reason} -> email_answer_gone(conn)
      end
    end)
  end

  @spec report(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def report(conn, params) do
    %{response: %{id: id}, poll: poll} = conn.assigns

    with_email_form(conn, params, fn ->
      case Open.report_response(poll, id) do
        :ok -> conn |> OpenPollAccess.delete_response() |> render_message(200, :reported)
        {:error, _reason} -> email_answer_gone(conn)
      end
    end)
  end

  defp with_email_form(conn, params, fun) do
    id = conn.assigns.response.id

    case OpenPollAccess.read_form_token(params["form"]) do
      {:ok, {:email, ^id}, _shown} -> fun.()
      {:expired, {:email, ^id}, _shown} -> email(conn, params)
      _ -> render_message(conn, 409, :other_answer)
    end
  end

  defp email_answer_gone(conn),
    do: conn |> OpenPollAccess.delete_response() |> render_message(404, :no_answer)

  # ---------------------------------------------------------------------------
  # What people sent
  # ---------------------------------------------------------------------------

  defp own_fields(params), do: Map.take(params, ["name", "answers"])

  # Only for a new answer: an address cannot be changed later. A tick without an
  # address is an error and not left out in silence.
  defp new_fields(params) do
    email = sent_email(params)

    params
    |> own_fields()
    |> Map.merge(%{
      "email" => email.address,
      "wants_link" => email.link?,
      "wants_date" => email.date?
    })
  end

  defp sent_email(params) do
    address = params["email"]

    %{
      address: if(is_binary(address), do: address, else: ""),
      link?: params["wants_link"] == "true",
      date?: params["wants_date"] == "true"
    }
  end

  defp sent_name(%{"name" => name}) when is_binary(name), do: name
  defp sent_name(_params), do: ""

  defp chosen_answers(%{"answers" => answers}) when is_map(answers) do
    for {id, answer} <- answers,
        value <- Vote.answers(),
        to_string(value) == answer,
        into: %{},
        do: {id, value}
  end

  defp chosen_answers(_params), do: %{}

  # Kept for the case that the form has to be shown again.
  defp put_form(conn, params, link_key, shown) do
    assign(conn, :sent, %{
      name: sent_name(params),
      answers: chosen_answers(params),
      email: sent_email(params),
      link_key: link_key,
      shown: shown
    })
  end

  # ---------------------------------------------------------------------------
  # Pages
  # ---------------------------------------------------------------------------

  defp render_poll(conn, error \\ nil) do
    %{poll: poll, settings: settings} = conn.assigns

    case page_state(poll, settings) do
      :open ->
        sent =
          conn.assigns[:sent] ||
            %{name: nil, answers: %{}, email: sent_email(%{}), link_key: nil, shown: nil}

        link_key = sent.link_key || OpenResponse.new_link_key()

        conn
        |> put_error_status(error)
        |> render_form(sent, error,
          subject: {:new, poll.id, link_key},
          email: sent.email,
          action: poll_path(conn),
          privacy_path:
            Routes.public_open_poll_path(conn, :privacy, conn.path_params["public_key"]),
          submit: dgettext("polls", "Send answer")
        )

      :unavailable ->
        conn |> put_error_status(error) |> render_message(:unavailable)

      state ->
        conn
        |> put_error_status(error)
        |> render_page("closed.html",
          state: state,
          not_saved?: not is_nil(error),
          totals: if(state == :ended, do: Open.public_totals(poll), else: %{}),
          pending?: state == :ended and Open.public_totals_pending?(poll, settings)
        )
    end
  end

  defp render_edit(conn, error \\ nil) do
    %{poll: poll, settings: settings, response: response} = conn.assigns

    if can_change?(poll, settings) do
      stored = %{
        name: response.name,
        answers: Map.new(response.votes, &{to_string(&1.option_id), &1.answer}),
        shown: nil
      }

      conn
      |> put_error_status(error)
      |> render_form(conn.assigns[:sent] || stored, error,
        subject: {:change, response.id},
        action: Routes.public_open_poll_path(conn, :change),
        privacy_path: Routes.public_open_poll_path(conn, :own_privacy),
        submit: dgettext("polls", "Save changes")
      )
    else
      conn |> put_error_status(error) |> render_own(error && :not_saved)
    end
  end

  # The token holds the terms of the poll and settings that are drawn here, not
  # those that were sent: people agree to what this page shows.
  defp render_form(conn, sent, error, opts) do
    %{poll: poll, settings: settings} = conn.assigns
    shown = Open.shown(poll, settings)
    again = dates_to_choose_again(poll, sent, shown)

    render_page(conn, "form.html",
      name: sent.name,
      answers: Map.drop(sent.answers, again),
      email: opts[:email],
      again: again,
      error: form_error(error, again, what_changed(sent.shown, shown)),
      form_token: OpenPollAccess.form_token(opts[:subject], shown),
      action: opts[:action],
      privacy_path: opts[:privacy_path],
      submit: opts[:submit]
    )
  end

  # Dates that are new or different since the form was opened, and those with an
  # answer that the poll does not offer any more.
  defp dates_to_choose_again(poll, sent, shown) do
    unknown = if sent.shown, do: shown -- sent.shown, else: []
    changed = for [id, _fingerprint] <- unknown, do: id
    offered = Keila.Polls.Poll.answers(poll)

    for option <- poll.options,
        id = to_string(option.id),
        id in changed or Map.get(sent.answers, id, :no) not in offered,
        do: id
  end

  defp what_changed(sent, shown) when sent in [nil, shown], do: nil

  defp what_changed(sent, shown) do
    case for([key, _] <- shown -- sent, key in ["terms", "details"], do: key) do
      ["terms" | _] -> :terms_changed
      ["details"] -> :details_changed
      [] -> :dates_changed
    end
  end

  # What changed comes first: it matters more than what else went wrong.
  defp form_error(nil, _again, _changed), do: nil
  defp form_error(_error, [_ | _], _changed), do: :dates_changed
  defp form_error(_error, [], changed) when not is_nil(changed), do: changed
  defp form_error(:options_changed, [], nil), do: :dates_changed

  defp form_error(%Ecto.Changeset{errors: errors}, _again, _changed) do
    case {errors[:name], errors[:email]} do
      {{_, [validation: :required]}, _} -> :no_name
      {nil, {_, [validation: :required]}} -> :no_email
      {nil, {_, [validation: :purpose]}} -> :no_purpose
      {nil, _} -> :invalid_email
      _ -> :invalid_name
    end
  end

  defp form_error(error, _again, _changed), do: error

  defp render_own(conn, message \\ nil) do
    %{poll: poll, settings: settings, response: response} = conn.assigns
    render_answer(conn, poll, settings, response, message)
  end

  defp render_answer(conn, poll, settings, response, message) do
    put_poll_locale(poll)

    conn
    |> assign(:poll, poll)
    |> assign(:settings, settings)
    |> render_page("answer.html",
      response: response,
      message: message,
      email_hint?: message == :saved and response.email not in [nil, ""],
      url: Open.answer_url(response),
      ended?: Open.ended?(poll),
      can_change?: can_change?(poll, settings),
      new_answer_path: conn.assigns[:new_answer_path]
    )
  end

  defp render_privacy(conn, back) do
    case OpenPollPage.notice(conn.assigns.poll, conn.assigns.settings) do
      nil -> render_message(conn, :unavailable)
      notice -> render_page(conn, "privacy.html", notice: notice, back: back)
    end
  end

  defp render_message(conn, status, message),
    do: conn |> put_status(status) |> render_message(message)

  # Without the poll: neither its title nor its theme says what it was about.
  defp render_message(conn, message) do
    conn
    |> assign(:wide?, true)
    |> assign(:page_title, dgettext("polls", "Date poll"))
    |> assign(:poll, nil)
    |> render("message.html", message: message, not_saved?: not_saved?(conn, message))
  end

  # Said to everybody who has just sent an answer, unless the message says it.
  defp not_saved?(%{method: "POST"} = conn, message),
    do:
      action_name(conn) in [:respond, :change] and
        message in [:unavailable, :unknown_link, :too_many, :open_link_again] and
        not stored_form?(OpenPollAccess.read_form_token(conn.params["form"]))

  defp not_saved?(_conn, _message), do: false

  defp render_page(conn, template, assigns) do
    conn
    |> assign(:wide?, true)
    |> assign(
      :page_title,
      dgettext("polls", "%{title} – date poll", title: conn.assigns.poll.title)
    )
    |> render(template, assigns)
  end

  defp put_error_status(conn, nil), do: conn
  defp put_error_status(conn, :too_many), do: put_status(conn, 429)
  defp put_error_status(conn, %Ecto.Changeset{}), do: put_status(conn, 422)
  defp put_error_status(conn, :invalid_answer), do: put_status(conn, 422)
  defp put_error_status(conn, _error), do: put_status(conn, 409)

  # Nobody answers without the privacy notice.
  defp page_state(poll, settings) do
    if is_nil(OpenPollNotice.texts()), do: :unavailable, else: Open.page_state(poll, settings)
  end

  # The maximum only counts for new answers.
  defp can_change?(poll, settings), do: page_state(poll, settings) in [:open, :full]

  defp poll_path(conn),
    do: Routes.public_open_poll_path(conn, :show, conn.path_params["public_key"])

  defp put_poll_locale(poll) do
    locale = if poll.language in Emails.languages(), do: poll.language, else: "en"
    Gettext.put_locale(KeilaWeb.Gettext.Backend, locale)
  end

  # ---------------------------------------------------------------------------
  # Plugs
  # ---------------------------------------------------------------------------

  defp put_headers(conn, opts), do: PublicLinks.put_privacy_headers(conn, opts)

  defp require_enabled(conn, _opts) do
    if Open.enabled?(), do: conn, else: conn |> render_message(404, :unknown_link) |> halt()
  end

  # The demo can be looked at. Its polls take no answers anyway, see
  # `Keila.Polls.Open.missing/2`; this also covers changing and deleting.
  defp refuse_in_demo(%{method: "POST"} = conn, _opts) do
    if Keila.Demo.enabled?(),
      do: conn |> render_message(403, :unavailable) |> halt(),
      else: conn
  end

  defp refuse_in_demo(conn, _opts), do: conn

  defp fetch_poll(conn, _opts) do
    found = Open.get_by_public_key(conn.path_params["public_key"])

    # A new answer is counted for the poll in `respond/2`: there the page keeps
    # what the person entered.
    subject =
      cond do
        is_nil(found) -> "unknown"
        conn.method == "POST" -> nil
        true -> to_string(elem(found, 0).id)
      end

    cond do
      not OpenPollAccess.within_limits?(conn, :views, subject) -> too_many(conn)
      is_nil(found) -> conn |> render_message(404, :unknown_link) |> halt()
      true -> assign_poll(conn, found)
    end
  end

  # After an error the page is drawn from the poll as it is now.
  defp reload_poll(conn),
    do: assign_poll(conn, Open.get_by_public_key(conn.path_params["public_key"]) || current(conn))

  defp current(conn), do: {conn.assigns.poll, conn.assigns.settings}

  defp assign_poll(conn, {poll, settings}) do
    put_poll_locale(poll)
    conn |> assign(:poll, poll) |> assign(:settings, settings)
  end

  # The two links have keys of their own: one does not pass for the other.
  defp fetch_link(conn, _opts) do
    %{"link_key" => key, "hmac" => hmac} = conn.path_params

    # Not counted for the poll: its answers can also be opened during a flood.
    if OpenPollAccess.within_limits?(conn, :views, nil) do
      verified =
        case action_name(conn) do
          :link -> Open.verify_answer_link(key, hmac)
          :email_link -> Open.verify_email_link(key, hmac)
        end

      case verified do
        {:ok, id} -> assign(conn, :response_id, id)
        :error -> conn |> render_message(404, :no_answer) |> halt()
      end
    else
      too_many(conn)
    end
  end

  defp fetch_own(conn, _opts) do
    # Whoever opened the link of the email has to answer the question first
    if conn.method == "GET" and OpenPollAccess.email_response_id(conn),
      do: conn |> redirect(to: Routes.public_open_poll_path(conn, :email)) |> halt(),
      else: fetch_answer(conn, OpenPollAccess.response_id(conn))
  end

  defp fetch_email(conn, _opts) do
    # Already confirmed in this browser, for example after going back
    if conn.method == "GET" and OpenPollAccess.response_id(conn),
      do: conn |> redirect(to: Routes.public_open_poll_path(conn, :answer)) |> halt(),
      else: fetch_answer(conn, OpenPollAccess.email_response_id(conn))
  end

  defp fetch_own_or_email(conn, _opts) do
    id = OpenPollAccess.response_id(conn) || OpenPollAccess.email_response_id(conn)
    fetch_answer(conn, id)
  end

  defp fetch_answer(conn, id) do
    cond do
      not OpenPollAccess.within_limits?(conn, :views, id && "answer:" <> id) ->
        too_many(conn)

      is_nil(id) ->
        conn |> render_message(403, :open_link_again) |> halt()

      own = Open.get_own_response(id) ->
        assign_own(conn, own)

      true ->
        conn
        |> OpenPollAccess.delete_response()
        |> render_message(404, :no_answer)
        |> halt()
    end
  end

  defp reload_own(conn) do
    case Open.get_own_response(conn.assigns.response.id) do
      nil -> conn
      own -> assign_own(conn, own)
    end
  end

  defp assign_own(conn, {response, poll, settings}),
    do: conn |> assign_poll({poll, settings}) |> assign(:response, response)

  defp too_many(conn), do: conn |> render_message(429, :too_many) |> halt()
end
