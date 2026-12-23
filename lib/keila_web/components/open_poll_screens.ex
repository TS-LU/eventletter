defmodule KeilaWeb.OpenPollScreens do
  @moduledoc """
  The parts of the organiser screens that only open date polls have: the choice
  who can answer, the settings in the form, the list of what is missing, the
  box with the link and the rows of people. See `Keila.Polls.Open`.
  """
  use Phoenix.Component
  use KeilaWeb.Gettext

  import KeilaWeb.IconHelper

  alias Keila.Polls.{Open, OpenSettings, OpenTable, Poll}
  alias KeilaWeb.{EventletterPermissions, PollView}
  alias KeilaWeb.Router.Helpers, as: Routes

  # ---------------------------------------------------------------------------
  # Form
  # ---------------------------------------------------------------------------

  attr :form, :map, required: true, doc: "see `KeilaWeb.PollController`"
  attr :conn, Plug.Conn, required: true
  attr :project_id, :any, required: true

  @doc "Who can answer: a choice while the poll is a draft, then a sentence."
  def audience(%{form: %{fixed?: true}} = assigns) do
    ~H"""
    <p id="poll-audience-fixed">
      {dgettext("polls", "Anyone with the link can answer. This is fixed.")}
    </p>
    """
  end

  def audience(assigns) do
    ~H"""
    <fieldset class="form-row" id="poll-audience">
      <legend class="mb-1">{dgettext("polls", "Who can answer?")}</legend>
      <div class="grid gap-3 sm:grid-cols-2">
        <label class="evp-audience" for="poll-audience-invited">
          <input
            type="radio"
            id="poll-audience-invited"
            name="poll[audience]"
            value="invited"
            checked={@form.audience == :invited}
          />
          <span>
            <span class="block font-bold">{dgettext("polls", "Invited contacts")}</span>
            <span class="block text-sm text-gray-400">
              {dgettext("polls", "Each person gets a personal link by email.")}
            </span>
          </span>
        </label>
        <div>
          <label
            class={["evp-audience h-full", @form.lock && "evp-audience--locked"]}
            for="poll-audience-open"
          >
            <input
              type="radio"
              id="poll-audience-open"
              name="poll[audience]"
              value="open"
              checked={@form.audience == :open and is_nil(@form.lock)}
              disabled={not is_nil(@form.lock)}
              aria-describedby={@form.lock && "poll-audience-lock"}
            />
            <span>
              <span class="block font-bold">{PollView.audience_label()}</span>
              <span class="block text-sm text-gray-400">
                {dgettext(
                  "polls",
                  "One link to pass on. Nobody has to be in your contacts."
                )}
              </span>
            </span>
          </label>
        </div>
      </div>
      <p :if={@form.lock} id="poll-audience-lock" class="text-sm text-amber-300">
        {lock_text(@form.lock)}
        <.privacy_link :if={@form.lock == :special_purpose} conn={@conn} project_id={@project_id} />
      </p>
      <p
        :if={is_nil(@form.lock) and @form.details_missing?}
        id="poll-audience-details"
        class="text-sm text-gray-400"
      >
        {dgettext(
          "polls",
          "For “Anyone with the link” the project still needs privacy details before the poll can open."
        )}
        <.privacy_link conn={@conn} project_id={@project_id} />
      </p>
    </fieldset>
    """
  end

  defp lock_text(:special_purpose), do: missing_text(:special_purpose)

  defp lock_text(:has_participants),
    do: dgettext("polls", "Not possible because contacts are already on the list.")

  defp lock_text(_other), do: PollView.error_message(:invalid_state)

  attr :conn, Plug.Conn, required: true
  attr :project_id, :any, required: true

  defp privacy_link(assigns) do
    ~H"""
    <a
      :if={EventletterPermissions.may?(@conn, :manage)}
      class="underline touch-target"
      href={Routes.project_settings_path(@conn, :show, @project_id, "privacy")}
    >
      {dgettext("polls", "Privacy settings")}
    </a>
    """
  end

  attr :form, :map, required: true
  attr :changeset, :map, required: true, doc: "of the poll"

  @doc """
  The question about special categories of data. Nothing is chosen in advance;
  an earlier answer is only named.
  """
  def sensitive_question(assigns) do
    assigns =
      assign(assigns,
        again?: again?(assigns.changeset),
        earlier: assigns.form.settings.data.sensitive_answer
      )

    ~H"""
    <div id="poll-sensitive" class={@again? && "p-3 rounded border border-red-500"}>
      <fieldset class="form-row" aria-describedby="poll-sensitive-help">
        <legend>
          {dgettext(
            "polls",
            "Can taking part or an answer reveal something about health, origin, political opinion, religion or belief, trade union membership, sex life or sexual orientation?"
          )}
        </legend>
        <p :if={@again?} class="form-errors" role="alert" id="poll-sensitive-again">
          {again_text()}
        </p>
        <div class="flex flex-wrap gap-x-6">
          <label
            :for={answer <- [:no, :unsure, :yes]}
            class="inline-flex items-center gap-2 min-h-11 cursor-pointer"
          >
            <input
              type="radio"
              name="poll[sensitive_answer]"
              value={answer}
              checked={@form.sensitive_answer == answer}
            />
            {sensitive_label(answer)}
          </label>
        </div>
        <div id="poll-sensitive-help" class="text-sm text-gray-400">
          <p :if={@earlier && not @again?}>
            {dgettext(
              "polls",
              "Answered so far: %{answer}. Answer again only if you change the title, description, place, meeting link or dates.",
              answer: sensitive_label(@earlier)
            )}
          </p>
          <p :if={@form.fixed?}>
            {dgettext("polls", "With “Yes” or “Not sure” nobody can answer any more after saving.")}
          </p>
          <p :if={not @form.fixed?}>
            {dgettext(
              "polls",
              "With “Yes” or “Not sure” this poll cannot be opened. Invite contacts instead."
            )}
          </p>
        </div>
      </fieldset>
    </div>
    """
  end

  @doc "Whether the poll was not saved because the question has to be answered again."
  def again?(changeset),
    do:
      match?(
        [{_, [validation: :ask_again]} | _],
        Keyword.get_values(changeset.errors, :sensitive_answer)
      )

  def again_text,
    do:
      dgettext(
        "polls",
        "You have changed details. Answer the question once more, then the poll is saved."
      )

  defp sensitive_label(:no), do: dgettext("polls", "No")
  defp sensitive_label(:unsure), do: dgettext("polls", "Not sure")
  defp sensitive_label(:yes), do: dgettext("polls", "Yes")

  attr :form, :map, required: true

  @doc "What the closed section \"More options\" holds for an open poll, in one line."
  def settings_summary(assigns) do
    ~H"""
    <p class="text-sm text-gray-400" id="poll-open-summary" data-audience="open">
      {retention_text(@form.settings.data.retention_days)}
      {dngettext(
        "polls",
        "At most %{count} answer.",
        "At most %{count} answers.",
        @form.settings.data.max_responses
      )}
    </p>
    """
  end

  defp retention_text(0), do: dgettext("polls", "Answers are deleted right after the end.")

  defp retention_text(days),
    do:
      dngettext(
        "polls",
        "Answers are deleted %{count} day after the end.",
        "Answers are deleted %{count} days after the end.",
        days
      )

  @doc "Whether \"More options\" needs attention because of these settings."
  def settings_open?(nil), do: false

  def settings_open?(%{audience: :open, settings: settings}) do
    defaults = %OpenSettings{}

    settings.errors != [] or
      Enum.any?([:retention_days, :max_responses, :show_totals], fn field ->
        Ecto.Changeset.get_field(settings, field) != Map.fetch!(defaults, field)
      end)
  end

  def settings_open?(_form), do: false

  attr :form, :map, required: true

  @doc "Deletion, counts for others and the maximum of answers."
  def settings_fields(assigns) do
    settings = assigns.form.settings

    assigns =
      assign(assigns,
        settings: settings,
        answered?: not is_nil(settings.data.first_response_at)
      )

    ~H"""
    <div class="flex flex-col gap-4 mt-2" id="poll-open-settings" data-audience="open">
      <div class="form-row">
        <label for="poll_open_retention_days">
          {dgettext("polls", "Delete the answers this many days after the end")}
        </label>
        <input
          type="number"
          id="poll_open_retention_days"
          name="poll[open][retention_days]"
          value={value(@settings, :retention_days)}
          min="0"
          max={if @answered?, do: @settings.data.retention_days, else: 90}
          class="text-black"
          aria-invalid={invalid?(@settings, :retention_days)}
          aria-describedby="poll-retention-help poll-retention-errors"
        />
        <.setting_errors id="poll-retention-errors" settings={@settings} field={:retention_days} />
        <p id="poll-retention-help" class="text-sm text-gray-400">
          {if @answered?,
            do:
              dgettext(
                "polls",
                "Someone has answered and was told this time. It can only be shortened."
              ),
            else: dgettext("polls", "0 to 90 days.")}
        </p>
      </div>
      <div class="form-row">
        <label for="poll_open_retention_reason">
          {dgettext("polls", "Why longer than 30 days?")}
        </label>
        <input
          type="text"
          id="poll_open_retention_reason"
          name="poll[open][retention_reason]"
          value={value(@settings, :retention_reason)}
          maxlength="1000"
          class="text-black"
          aria-invalid={invalid?(@settings, :retention_reason)}
          aria-describedby="poll-reason-help poll-reason-errors"
        />
        <.setting_errors id="poll-reason-errors" settings={@settings} field={:retention_reason} />
        <p id="poll-reason-help" class="text-sm text-gray-400">
          {dgettext("polls", "Only needed from 31 days on.")}
        </p>
      </div>
      <%= if @answered? and not @settings.data.show_totals do %>
        <p class="text-sm text-gray-400" id="poll-totals-fixed">
          {dgettext(
            "polls",
            "People with the link do not see any numbers. This is fixed because someone has already answered."
          )}
        </p>
      <% else %>
        <div>
          <div class="form-row form-row-checkbox min-h-11">
            <input type="hidden" name="poll[open][show_totals]" value="false" />
            <input
              type="checkbox"
              id="poll_open_show_totals"
              name="poll[open][show_totals]"
              value="true"
              checked={Ecto.Changeset.get_field(@settings, :show_totals)}
              class="shrink-0"
              aria-describedby="poll-totals-help"
            />
            <label for="poll_open_show_totals">
              {dgettext(
                "polls",
                "After the end, show everyone with the link how many people can come on which date"
              )}
            </label>
          </div>
          <.setting_errors id="poll-totals-errors" settings={@settings} field={:show_totals} />
          <p id="poll-totals-help" class="text-sm text-gray-400">
            {dgettext(
              "polls",
              "Only dates with at least 5 answers. After the first answer this can only be switched off."
            )}
          </p>
        </div>
      <% end %>
      <div class="form-row">
        <label for="poll_open_max_responses">{dgettext("polls", "Maximum number of answers")}</label>
        <input
          type="number"
          id="poll_open_max_responses"
          name="poll[open][max_responses]"
          value={value(@settings, :max_responses)}
          min="1"
          max="1000"
          class="text-black"
          aria-invalid={invalid?(@settings, :max_responses)}
          aria-describedby="poll-maximum-help poll-maximum-errors"
        />
        <.setting_errors id="poll-maximum-errors" settings={@settings} field={:max_responses} />
        <p id="poll-maximum-help" class="text-sm text-gray-400">
          {dgettext("polls", "Up to 1,000.")}
        </p>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :settings, :map, required: true
  attr :field, :atom, required: true

  defp setting_errors(assigns) do
    ~H"""
    <p :if={invalid?(@settings, @field)} class="form-errors" id={@id}>
      {setting_error(@field, @settings)}
    </p>
    """
  end

  defp setting_error(:retention_days, %{data: %{first_response_at: nil}}),
    do: dgettext("polls", "Please enter a number from 0 to 90.")

  defp setting_error(:retention_days, %{data: %{retention_days: days}}),
    do: dgettext("polls", "Please enter a number from 0 to %{days}.", days: days)

  defp setting_error(:retention_reason, _settings),
    do: dgettext("polls", "Please say in up to 1,000 characters why you need more than 30 days.")

  defp setting_error(:max_responses, _settings),
    do: dgettext("polls", "Please enter a number from 1 to 1,000.")

  defp setting_error(_field, _settings),
    do: dgettext("polls", "Someone has already answered, so this can no longer be switched on.")

  defp invalid?(settings, field), do: Keyword.has_key?(settings.errors, field)

  # What was typed, also when it is not a number.
  defp value(%{params: params} = settings, field) do
    case params do
      %{} -> Map.get(params, to_string(field), Ecto.Changeset.get_field(settings, field))
      nil -> Ecto.Changeset.get_field(settings, field)
    end
  end

  attr :changeset, :map, required: true

  @doc "What is wrong with the closing time of a poll that was sent."
  def closing_time_errors(assigns) do
    assigns =
      assign(
        assigns,
        :errors,
        if(assigns.changeset.action,
          do: Keyword.get_values(assigns.changeset.errors, :closes_at),
          else: []
        )
      )

    ~H"""
    <p :if={@errors != []} class="form-errors" id="poll-closes-at-errors">
      <span :for={error <- @errors} class="block">{closing_time_error(error)}</span>
    </p>
    """
  end

  defp closing_time_error({_message, meta} = error) do
    case meta[:validation] do
      :after_last_date ->
        dgettext("polls", "The end can be at the last date at the latest.")

      :answered ->
        dgettext(
          "polls",
          "Someone has already answered. The end can only be moved to an earlier time."
        )

      :past ->
        dgettext("polls", "This time has passed. To end the poll now, close it on its page.")

      :required ->
        dgettext("polls", "Enter an end or at least one date.")

      _other ->
        KeilaWeb.ErrorHelpers.translate_error(error)
    end
  end

  # ---------------------------------------------------------------------------
  # Poll page
  # ---------------------------------------------------------------------------

  attr :conn, Plug.Conn, required: true
  attr :project_id, :any, required: true
  attr :poll, Poll, required: true
  attr :missing, :list, required: true, doc: "see `Keila.Polls.Open.missing/2`"

  @doc "What keeps the poll from being opened or, while it runs, from being answered."
  def missing_box(assigns) do
    assigns = assign(assigns, running?: assigns.poll.state == :open)

    ~H"""
    <section
      id="poll-missing"
      class={[
        "p-4 rounded bg-gray-800 border flex flex-col gap-2",
        if(@running?, do: "border-red-500", else: "border-amber-500")
      ]}
    >
      <h2 class="font-semibold">
        {if @running?,
          do: dgettext("polls", "Nobody can answer at the moment"),
          else: dgettext("polls", "This poll cannot be opened yet")}
      </h2>
      <ul class="flex flex-col gap-2">
        <li :for={reason <- @missing} class="flex flex-wrap gap-x-3">
          <span>{missing_text(reason)}</span>
          <a
            :if={target = missing_target(@conn, @project_id, @poll, reason)}
            href={elem(target, 1)}
            class="underline touch-target"
          >
            {elem(target, 0)}
          </a>
        </li>
      </ul>
    </section>
    """
  end

  @doc "One reason of `Keila.Polls.Open.missing/2` in words."
  def missing_text(:special_purpose),
    do:
      dgettext(
        "polls",
        "Because of the purpose of your organisation, taking part alone is sensitive information. Invite contacts with a personal link."
      )

  def missing_text(:sensitive_question),
    do: dgettext("polls", "The question about sensitive information is not answered.")

  def missing_text(:sensitive),
    do:
      dgettext(
        "polls",
        "This poll can reveal sensitive information. Invite contacts with a personal link."
      )

  def missing_text(:no_dates), do: dgettext("polls", "There is no date yet.")

  def missing_text(:demo),
    do: dgettext("polls", "In the demo, open polls can be viewed but not opened.")

  def missing_text(:deletion_overdue),
    do:
      dgettext(
        "polls",
        "Old answers in this installation were not deleted in time. Please tell the person who runs EventLetter."
      )

  def missing_text(:privacy_url),
    do: dgettext("polls", "The link to your privacy policy is missing.")

  def missing_text(field),
    do:
      dgettext("polls", "Missing for the privacy notice: %{detail}.",
        detail: KeilaWeb.ProjectSettingsView.missing_label(field)
      )

  defp missing_target(_conn, _project_id, _poll, reason)
       when reason in [:demo, :deletion_overdue],
       do: nil

  defp missing_target(conn, project_id, poll, reason)
       when reason in [:sensitive_question, :no_dates, :sensitive] do
    if may_edit?(conn, poll),
      do: {dgettext("polls", "Edit poll"), Routes.poll_path(conn, :edit, project_id, poll.id)}
  end

  defp missing_target(conn, project_id, %Poll{state: state}, :special_purpose) do
    if state == :draft and EventletterPermissions.may?(conn, :edit),
      do: {dgettext("polls", "New poll"), Routes.poll_path(conn, :new, project_id)}
  end

  defp missing_target(conn, project_id, _poll, _detail) do
    if EventletterPermissions.may?(conn, :manage),
      do:
        {dgettext("polls", "Privacy settings"),
         Routes.project_settings_path(conn, :show, project_id, "privacy")}
  end

  @doc "Whether the role of the request may change the poll in its state."
  def may_edit?(conn, %Poll{} = poll) do
    PollView.editable?(poll) and not Open.ended?(poll) and
      (EventletterPermissions.may?(conn, :manage) or
         (EventletterPermissions.may?(conn, :edit) and poll.state == :draft))
  end

  attr :conn, Plug.Conn, required: true
  attr :project_id, :any, required: true
  attr :poll, Poll, required: true
  attr :settings, OpenSettings, required: true
  attr :missing, :list, required: true
  attr :ended?, :boolean, required: true
  attr :answer_count, :integer, required: true
  attr :visitor_address?, :boolean, required: true

  @doc "The link to pass on, how many have answered, and when it all ends."
  def link_box(%{poll: %{state: :draft}} = assigns) do
    ~H"""
    <section id="poll-link" class="p-4 rounded bg-gray-800">
      <h2 class="font-semibold">{dgettext("polls", "Link to pass on")}</h2>
      <p class="text-gray-300">
        {dgettext("polls", "The link appears here as soon as the poll is open.")}
      </p>
    </section>
    """
  end

  def link_box(assigns) do
    assigns =
      assign(assigns,
        url: Routes.public_open_poll_url(assigns.conn, :show, assigns.settings.public_key),
        works?: not assigns.ended? and assigns.missing == [],
        full?: not assigns.ended? and assigns.answer_count >= assigns.settings.max_responses,
        may_manage?: EventletterPermissions.may?(assigns.conn, :manage)
      )

    ~H"""
    <section id="poll-link" class="p-4 rounded bg-gray-800 flex flex-col gap-3 max-w-3xl">
      <h2 class="font-semibold" id="poll-link-title">{dgettext("polls", "Link to pass on")}</h2>
      <div class="flex flex-col sm:flex-row gap-3" x-data="{ copied: false, manual: false }">
        <input
          type="text"
          readonly
          value={@url}
          class="text-black w-full min-w-0 min-h-11 flex-1"
          aria-labelledby="poll-link-title"
          x-ref="link"
          @click="$el.select()"
        />
        <button
          :if={@works?}
          type="button"
          class="button button--cta justify-center shrink-0 min-h-11"
          data-test="poll-link-copy"
          style="display: none"
          x-show="true"
          @click="
            copied = false
            manual = false
            const byHand = () => { $refs.link.focus(); $refs.link.select(); manual = true }
            if (navigator.clipboard?.writeText) {
              navigator.clipboard.writeText($refs.link.value).then(() => { copied = true }, byHand)
            } else {
              byHand()
            }
          "
        >
          {render_icon(:clipboard)}
          <span x-show="!copied">{dgettext("polls", "Copy link")}</span>
          <span x-show="copied" style="display: none">{dgettext("polls", "Copied")}</span>
        </button>
        <span class="sr-only" role="status">
          <span x-show="copied" style="display: none">{dgettext("polls", "Copied")}</span>
          <span x-show="manual" style="display: none">
            {dgettext("eventletter", "Please copy the selected text manually.")}
          </span>
        </span>
      </div>
      <p :if={@works? or (@may_manage? and not @ended?)} class="flex flex-wrap gap-x-6">
        <a
          :if={@works?}
          href={@url}
          target="_blank"
          rel="noopener noreferrer"
          class="underline touch-target"
        >
          {dgettext("polls", "View page")}
        </a>
        <a
          :if={@may_manage? and not @ended?}
          href={Routes.poll_answers_path(@conn, :confirm_link, @project_id, @poll.id)}
          class="underline touch-target"
          data-test="poll-link-renew"
        >
          {dgettext("polls", "Create a new link")}
        </a>
      </p>
      <p id="poll-link-numbers" class="text-gray-300">
        <%= if @ended? do %>
          {dgettext("polls", "Ended on %{date}.", date: format_time(Open.ended_at(@poll), @poll))}
        <% else %>
          {dngettext(
            "polls",
            "%{answers} of at most %{count} answer.",
            "%{answers} of at most %{count} answers.",
            @settings.max_responses,
            answers: @answer_count
          )}
          {dgettext("polls", "Ends on %{date}.", date: format_time(@poll.closes_at, @poll))}
        <% end %>
        <span :if={is_nil(@settings.purged_at) and kept?(@poll, @settings)}>
          {dgettext("polls", "All answers are deleted on %{date}.",
            date: OpenTable.day(Open.delete_after(@poll, @settings), @poll)
          )}
        </span>
      </p>
      <p :if={@full?} class="text-amber-300" id="poll-full">
        {dgettext("polls", "The maximum is reached. Nobody else can answer.")}
        <a
          :if={may_edit?(@conn, @poll)}
          href={
            Routes.poll_path(@conn, :edit, @project_id, @poll.id) <> "#poll_open_max_responses"
          }
          class="underline touch-target"
        >
          {dgettext("polls", "Raise the maximum")}
        </a>
      </p>
      <p
        :if={not @ended? and not @visitor_address?}
        class="text-sm text-amber-300"
        id="poll-no-address"
      >
        {dgettext(
          "polls",
          "EventLetter does not see the addresses of visitors. The protection against misuse then only works for the poll as a whole. The person who runs EventLetter can set TRUSTED_PROXIES."
        )}
      </p>
      <p :if={@settings.reported_count > 0} class="text-amber-300" id="poll-reported">
        {dngettext(
          "polls",
          "%{count} person reported that an answer was not theirs.",
          "%{count} people reported that an answer was not theirs.",
          @settings.reported_count
        )}
      </p>
    </section>
    """
  end

  defp kept?(poll, settings) do
    delete_after = Open.delete_after(poll, settings)
    not is_nil(delete_after) and DateTime.after?(delete_after, DateTime.utc_now())
  end

  attr :poll, Poll, required: true
  attr :answer_count, :integer, required: true

  @doc "What is left once the answers are deleted."
  def deleted_note(assigns) do
    ~H"""
    <p id="poll-answers-deleted" class="text-gray-300">
      {dgettext("polls", "The answers have been deleted.")}
      <span :if={@answer_count}>
        {dngettext("polls", "There was %{count}.", "There were %{count}.", @answer_count)}
      </span>
    </p>
    """
  end

  attr :conn, Plug.Conn, required: true
  attr :project_id, :any, required: true
  attr :poll, Poll, required: true
  attr :responses, :list, required: true, doc: "those of the page"
  attr :page, :integer, required: true

  @doc "The people as rows for phones, where the table would be too wide."
  def people_rows(assigns) do
    ~H"""
    <ul class="md:hidden border-t border-gray-700" id="poll-open-people">
      <li
        :for={response <- @responses}
        class="py-2 border-b border-gray-700 flex flex-col gap-1"
        id={"poll-answer-row-#{response.id}"}
      >
        <div class="flex items-start justify-between gap-3">
          <div class="min-w-0 [overflow-wrap:anywhere]">
            {response.name}
            <.person_details response={response} poll={@poll} />
          </div>
          <.delete_link
            conn={@conn}
            project_id={@project_id}
            poll={@poll}
            response={response}
            page={@page}
          />
        </div>
        <details class="text-sm">
          <summary class="cursor-pointer inline-flex items-center min-h-11 underline">
            {dgettext("polls", "Show answers")}
          </summary>
          <ul>
            <% answers = answers_of(response) %>
            <li :for={option <- @poll.options} class="py-1">
              <span aria-hidden="true">{PollView.answer_symbol(answers[option.id])}</span>
              {PollView.labelled(
                Keila.Polls.OptionText.text(option, @poll),
                PollView.answer_label(answers[option.id])
              )}
            </li>
          </ul>
        </details>
      </li>
    </ul>
    """
  end

  attr :response, :map, required: true
  attr :poll, Poll, required: true

  @doc "When a person answered and what they asked for, below their name."
  def person_details(assigns) do
    ~H"""
    <span class="block text-xs text-gray-400">{format_time(@response.inserted_at, @poll)}</span>
    <span :if={@response.wants_date} class="block text-xs text-gray-400">
      {dgettext("polls", "wants to know the date")}
    </span>
    """
  end

  attr :conn, Plug.Conn, required: true
  attr :project_id, :any, required: true
  attr :poll, Poll, required: true
  attr :response, :map, required: true
  attr :page, :integer, required: true

  @doc "Leads to the page that asks before one answer is deleted."
  def delete_link(assigns) do
    ~H"""
    <a
      :if={EventletterPermissions.may?(@conn, :manage)}
      href={
        Routes.poll_answers_path(@conn, :confirm_delete, @project_id, @poll.id, @response.id,
          page: @page
        )
      }
      class="button button--text shrink-0 min-h-11"
      aria-label={
        dgettext("polls", "Delete the answer of %{name}, %{time}",
          name: @response.name,
          time: format_time(@response.inserted_at, @poll)
        )
      }
      data-test="poll-answer-delete"
    >
      {dgettext("polls", "Delete")}
    </a>
    """
  end

  attr :conn, Plug.Conn, required: true
  attr :path, :any, required: true, doc: "function from the number of a page to its address"
  attr :page, :integer, required: true
  attr :pages, :integer, required: true

  @doc "Earlier and later answers."
  def pages(assigns) do
    ~H"""
    <nav
      :if={@pages > 1}
      class="flex flex-wrap items-center gap-4"
      aria-label={dgettext("polls", "Pages of the answers")}
    >
      <a :if={@page > 1} href={@path.(@page - 1)} class="underline touch-target" rel="prev">
        {dgettext("polls", "Later answers")}
      </a>
      <span class="text-sm text-gray-300">
        {dgettext("polls", "Page %{page} of %{pages}", page: @page, pages: @pages)}
      </span>
      <a :if={@page < @pages} href={@path.(@page + 1)} class="underline touch-target" rel="next">
        {dgettext("polls", "Earlier answers")}
      </a>
    </nav>
    """
  end

  @doc "What an event takes over from an open poll, and what it does not."
  def event_from_open_poll_note,
    do:
      dgettext(
        "polls",
        "The event takes over the texts and the date. Nobody is signed up for it yet."
      )

  @doc "The answers of a person by the id of the date."
  def answers_of(response), do: Map.new(response.votes, &{&1.option_id, &1.answer})

  @doc "The names of the people who gave this answer to a date."
  def names_of(responses, option, answer) do
    for response <- responses,
        Enum.any?(response.votes, &(&1.option_id == option.id and &1.answer == answer)),
        do: response.name
  end

  defp format_time(time, poll), do: PollView.format_datetime(time, poll)

  attr :poll, Keila.Polls.Poll, required: true
  attr :count, :integer, required: true, doc: "`Keila.Polls.OpenMailer.date_recipient_count/1`"

  @doc "Says who gets an email as soon as a date is saved."
  def date_emails_note(assigns) do
    ~H"""
    <p :if={@count > 0 or is_nil(@poll.sender_id)} class="text-sm text-gray-300" id="poll-date-emails">
      {if is_nil(@poll.sender_id),
        do:
          dgettext(
            "polls",
            "This poll has no sender, so nobody gets the date by email."
          ),
        else:
          dngettext(
            "polls",
            "%{count} person asked for the date and gets an email with a calendar file, only once. We then delete the address.",
            "%{count} people asked for the date and get an email with a calendar file, only once. We then delete the addresses.",
            @count
          )}
    </p>
    """
  end

  attr :poll, Keila.Polls.Poll, required: true, doc: "with its options"
  attr :settings, OpenSettings, required: true

  @doc "The page for people with the link, on which nothing can be sent."
  def page_preview(assigns) do
    ~H"""
    <KeilaWeb.OpenPollPage.form_page
      poll={@poll}
      settings={@settings}
      preview={true}
      email={%{address: "", link?: false, date?: false}}
    />
    """
  end
end
