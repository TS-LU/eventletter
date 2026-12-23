defmodule KeilaWeb.OpenPollPage do
  @moduledoc """
  Parts of the public page of an open date poll. They need no `conn`, so the
  preview for organisers draws the same page.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  import KeilaWeb.PublicPollView,
    only: [
      answer_button_class: 1,
      answer_cell_class: 1,
      answer_label: 1,
      answer_symbol: 1,
      answer_values: 1,
      calendar: 1,
      format_option: 2,
      progress_parts: 1
    ]

  alias Keila.Events.Emails
  alias Keila.Polls.{Open, OpenResponse, OpenSettings, Poll}
  alias Keila.ProjectSettings
  alias KeilaWeb.OpenPollNotice

  @doc """
  The privacy notice of a poll as a map with `first_level`, `objection`,
  `second_level` and `policy_url`, the privacy policy of the organisation, or
  `nil` while there are no texts.
  """
  @spec notice(Poll.t(), OpenSettings.t()) :: map() | nil
  def notice(poll, settings) do
    if texts = OpenPollNotice.texts() do
      project = ProjectSettings.get_or_new(poll.project_id)

      %{
        first_level: texts.first_level(poll, settings, project),
        objection: texts.objection(poll, settings, project),
        second_level: texts.second_level(poll, settings, project),
        policy_url: project.privacy_url
      }
    end
  end

  # ---------------------------------------------------------------------------

  attr :poll, Poll, required: true, doc: "With its options"
  attr :settings, OpenSettings, required: true
  attr :preview, :boolean, default: false, doc: "Draws the form with a locked button"
  attr :action, :string, default: nil
  attr :token, :string, default: nil
  attr :name, :string, default: nil
  attr :answers, :map, default: %{}, doc: "Chosen answers: `%{option_id => :yes}`"
  attr :again, :any, default: [], doc: "Ids of the dates that have to be chosen again"

  attr :email, :map,
    default: nil,
    doc: "`address`, `link?` and `date?` of a new answer; `nil` when it is changed"

  attr :error, :any, default: nil, doc: "See `error_text/1`"
  attr :privacy_path, :string, default: nil
  attr :submit, :string, default: nil, doc: "Text of the button"

  @doc "The poll with the form to answer it."
  def form_page(assigns) do
    assigns =
      assigns
      |> assign(:notice, notice(assigns.poll, assigns.settings))
      |> assign(:progress, progress_parts(length(assigns.poll.options)))
      |> assign(:submit, assigns.submit || dgettext("polls", "Send answer"))

    ~H"""
    <.card>
      <.head poll={@poll} />
      <p>
        {dgettext("polls", "Answers are possible until %{date}.", date: end_text(@poll))}
      </p>

      <.error_box :if={@error} error={@error} again={@again} />

      <form
        method={if(!@preview, do: "post")}
        action={@action && @action <> "#message"}
        class="[counter-reset:answered] flex flex-col gap-4 min-w-0"
        id="open-poll-form"
      >
        <input :if={@token} type="hidden" name="form" value={@token} />

        <div class="flex flex-col gap-1">
          <label for="open-poll-name" class="font-semibold">
            {dgettext("polls", "Name or initials")}
          </label>
          <input
            type="text"
            id="open-poll-name"
            name="name"
            value={@name}
            required
            maxlength="100"
            autocomplete="name"
            class={[
              "border-2 rounded p-2 min-h-[2.75rem] text-base w-full",
              if(@error in [:no_name, :invalid_name], do: "!border-red-600", else: "border-gray-300")
            ]}
            aria-invalid={@error in [:no_name, :invalid_name] && "true"}
            aria-describedby={
              if(@error in [:no_name, :invalid_name],
                do: "open-poll-name-error open-poll-name-help",
                else: "open-poll-name-help"
              )
            }
          />
          <p
            :if={@error in [:no_name, :invalid_name]}
            id="open-poll-name-error"
            class="font-semibold text-red-800"
          >
            {error_text(@error)}
          </p>
          <p id="open-poll-name-help" class="text-sm text-gray-600">
            {dgettext("polls", "Initials are enough. The organisers see them with your answer.")}
          </p>
        </div>

        <%!-- People do not see this field; programs that fill in everything do. --%>
        <div class="hidden" aria-hidden="true">
          <input type="text" name="extra_details" tabindex="-1" autocomplete="off" />
        </div>

        <p>{dgettext("polls", "Please mark for each date whether you can come.")}</p>

        <%= for {month, dates} <- calendar(@poll) do %>
          <h2 class="text-lg font-semibold border-b border-gray-300 pb-1">{month}</h2>
          <ul class="flex flex-col gap-3">
            <li
              :for={date <- dates}
              id={"poll-date-#{date.id}"}
              class="border-2 border-gray-300 rounded-lg p-3 has-[:checked]:[counter-increment:answered]"
            >
              <fieldset class="flex flex-col gap-3 min-w-0">
                <legend class="sr-only">{date.text}</legend>
                <.date_line date={date} />
                <p
                  :if={date.id in @again}
                  id={"poll-date-#{date.id}-again"}
                  class="font-semibold text-red-800"
                >
                  {dgettext("polls", "Please choose again.")}
                </p>
                <div class={[
                  "grid gap-2",
                  if(@poll.allow_maybe, do: "grid-cols-1 sm:grid-cols-3", else: "grid-cols-2")
                ]}>
                  <label :for={value <- answer_values(@poll)} class="flex">
                    <input
                      type="radio"
                      name={"answers[#{date.id}]"}
                      value={value}
                      checked={@answers[date.id] == value}
                      required={date.id in @again}
                      aria-describedby={date.id in @again && "poll-date-#{date.id}-again"}
                      class="peer sr-only"
                    />
                    <span class={["w-full", answer_button_class(value)]}>
                      <span aria-hidden="true">{answer_symbol(value)}</span>
                      {answer_label(value)}
                    </span>
                  </label>
                </div>
              </fieldset>
            </li>
          </ul>
        <% end %>

        <.email_fields
          :if={@email && Open.emails?(@poll)}
          email={@email}
          error={@error in email_errors() && @error}
          date?={Open.date_emails?(@poll, @settings)}
        />

        <.first_level notice={@notice} privacy_path={@privacy_path} />

        <div class="border-t border-gray-300 pt-4 flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between sm:gap-4">
          <div>
            <p :if={length(@poll.options) > 1} class="font-semibold">
              {elem(@progress, 0)}<span class="before:content-[counter(answered)]"></span>{elem(
                @progress,
                1
              )}
            </p>
            <p id="open-poll-hint" class="text-sm text-gray-700">
              {dgettext("polls", "Dates without an answer are saved as “No”.")}
            </p>
          </div>
          <button
            type="submit"
            disabled={@preview}
            class="button button--cta button--large w-full sm:w-auto shrink-0 min-h-12 justify-center"
            aria-describedby="open-poll-hint"
          >
            {@submit}
          </button>
        </div>
      </form>
    </.card>
    """
  end

  attr :email, :map, required: true
  attr :error, :any, required: true
  attr :date?, :boolean, required: true

  # Two separate ticks, both off: the address is used only for what was chosen.
  defp email_fields(assigns) do
    ~H"""
    <fieldset class="border-t border-gray-300 pt-4 flex flex-col gap-3 min-w-0" id="open-poll-emails">
      <legend class="sr-only">{dgettext("polls", "Emails to you")}</legend>
      <div class="flex flex-col gap-1">
        <label for="open-poll-email" class="font-semibold">
          {dgettext("polls", "Email address (optional)")}
        </label>
        <input
          type="email"
          id="open-poll-email"
          name="email"
          value={@email.address}
          maxlength="254"
          autocomplete="email"
          class={[
            "border-2 rounded p-2 min-h-[2.75rem] text-base w-full",
            if(@error, do: "!border-red-600", else: "border-gray-300")
          ]}
          aria-invalid={@error && "true"}
          aria-describedby={
            if(@error,
              do: "open-poll-email-error open-poll-email-help",
              else: "open-poll-email-help"
            )
          }
        />
        <p :if={@error} id="open-poll-email-error" class="font-semibold text-red-800">
          {error_text(@error)}
        </p>
        <p id="open-poll-email-help" class="text-sm text-gray-600">
          {dgettext("polls", "Only for the emails that you choose here.")}
        </p>
      </div>
      <.email_tick name="wants_link" checked={@email.link?}>
        {dgettext("polls", "Send me my personal link")}
      </.email_tick>
      <.email_tick :if={@date?} name="wants_date" checked={@email.date?}>
        {dgettext("polls", "Tell me the date that was chosen")}
      </.email_tick>
    </fieldset>
    """
  end

  attr :name, :string, required: true
  attr :checked, :boolean, required: true
  slot :inner_block, required: true

  defp email_tick(assigns) do
    ~H"""
    <label class="flex items-center gap-3 min-h-[2.75rem]">
      <input
        type="checkbox"
        name={@name}
        value="true"
        checked={@checked}
        class="w-6 h-6 shrink-0 rounded border-2 border-gray-400"
      />
      <span>{render_slot(@inner_block)}</span>
    </label>
    """
  end

  defp email_errors, do: [:no_email, :invalid_email, :no_purpose]

  attr :notice, :map, required: true
  attr :privacy_path, :string, required: true

  defp first_level(%{notice: nil} = assigns) do
    ~H"""
    <p class="p-4 border border-gray-300 rounded text-sm text-gray-700">
      {dgettext("polls", "The privacy notice will be shown here.")}
    </p>
    """
  end

  defp first_level(%{notice: %{first_level: [main | more]}} = assigns) do
    assigns = assign(assigns, main: main, more: more)

    ~H"""
    <section
      class="text-sm text-gray-700 flex flex-col gap-3"
      aria-label={dgettext("events", "Privacy")}
      id="open-poll-notice"
    >
      <p><strong>{dgettext("events", "Privacy")}</strong> – {@main}</p>
      <%!-- The preview of the organisers has no page to link to --%>
      <div>
        <p>{dgettext("polls", "More, also about your rights and how to complain:")}</p>
        <a
          :if={@privacy_path}
          href={@privacy_path}
          class="underline inline-flex items-center min-h-[2.75rem]"
        >
          {dgettext("polls", "Privacy notice of this poll")}
        </a>
        <p :if={!@privacy_path} class="underline">
          {dgettext("polls", "Privacy notice of this poll")}
        </p>
      </div>
      <p :for={text <- @more}>{text}</p>
      <p class="p-3 border-2 border-gray-300 rounded" id="open-poll-objection">
        <strong>{dgettext("polls", "Your right to object")}</strong> – {@notice.objection}
      </p>
    </section>
    """
  end

  # ---------------------------------------------------------------------------

  attr :class, :string, default: nil
  slot :inner_block, required: true

  @doc "The white card of a public page."
  def card(assigns) do
    ~H"""
    <div class={[
      "bg-white text-gray-900 rounded p-4 sm:p-6 md:p-8 flex flex-col gap-4 min-w-0",
      "[overflow-wrap:anywhere]",
      @class
    ]}>
      {render_slot(@inner_block)}
    </div>
    """
  end

  attr :poll, Poll, required: true

  @doc "What the poll is about: title, place, description and the fixed date."
  def head(assigns) do
    ~H"""
    <h1 class="text-2xl font-bold">{@poll.title}</h1>
    <p :if={@poll.location}>
      <span class="font-semibold">{dgettext("polls", "Where")}:</span> {@poll.location}
    </p>
    <%!-- The link itself is not public --%>
    <p :if={@poll.online_meeting_url}>
      {dgettext("polls", "The meeting takes place online. You get the link from the organisers.")}
    </p>
    <p
      :if={note = Keila.Polls.Emails.time_zone_note(@poll, @poll.options, @poll.closes_at)}
      class="text-sm text-gray-600"
      data-test="time-zone"
    >
      {note}
    </p>
    <p :if={@poll.description} class="whitespace-pre-line">{@poll.description}</p>
    <.fixed_date poll={@poll} />
    """
  end

  attr :poll, Poll, required: true

  @doc "The date that was fixed, if there is one."
  def fixed_date(assigns) do
    ~H"""
    <p
      :if={chosen = Enum.find(@poll.options, &(&1.id == @poll.chosen_option_id))}
      class="p-3 bg-green-100 rounded font-semibold"
    >
      {dgettext("polls", "The date has been fixed:")} {format_option(chosen, @poll)}
    </p>
    """
  end

  attr :date, :map, required: true

  defp date_line(assigns) do
    ~H"""
    <div class="flex items-center gap-3" aria-hidden="true">
      <div class="flex items-center justify-center w-14 h-14 rounded-lg bg-gray-800 text-white shrink-0">
        <span class="text-2xl font-bold leading-none">{@date.day}</span>
      </div>
      <div class="flex flex-col">
        <span class="font-semibold">{@date.weekday}, {@date.date}</span>
        <span class={["text-gray-700", @date.time && "whitespace-nowrap"]}>
          {@date.time || @date.text}
        </span>
      </div>
    </div>
    """
  end

  attr :poll, Poll, required: true
  attr :totals, :map, required: true, doc: "`Keila.Polls.Open.public_totals/1`"
  attr :pending, :boolean, default: false, doc: "The poll has just ended, counts may follow"

  @doc "The dates of a poll that has ended, with the counts that may be shown."
  def ended_dates(assigns) do
    ~H"""
    <%= for {month, dates} <- calendar(@poll) do %>
      <h2 class="text-lg font-semibold border-b border-gray-300 pb-1">{month}</h2>
      <ul class="flex flex-col gap-3">
        <li
          :for={date <- dates}
          id={"poll-date-#{date.id}"}
          class="border-2 border-gray-300 rounded-lg p-3 flex flex-col gap-2"
        >
          <span class="sr-only">{date.text}</span>
          <.date_line date={date} />
          <p :if={counts = @totals[date.id]} class="text-sm text-gray-700">
            {Enum.map_join(
              answer_values(@poll),
              " · ",
              &KeilaWeb.PollView.labelled(answer_label(&1), counts[&1])
            )}
          </p>
          <p :if={@totals != %{} and is_nil(@totals[date.id])} class="text-sm text-gray-700">
            {dgettext("polls", "Fewer than %{count} answers, so no numbers are shown.",
              count: Open.min_public_answers()
            )}
          </p>
        </li>
      </ul>
    <% end %>
    <p :if={@totals == %{}} class="text-sm text-gray-700" id="open-poll-no-totals">
      {if @pending,
        do:
          dgettext(
            "polls",
            "The answers are still being counted. Please reload this page in a minute."
          ),
        else: dgettext("polls", "No numbers are shown for this poll.")}
    </p>
    """
  end

  attr :poll, Poll, required: true
  attr :response, OpenResponse, required: true, doc: "With its votes"

  @doc "Name and answers of one person."
  def own_answers(assigns) do
    assigns =
      assign(assigns, :answers, Map.new(assigns.response.votes, &{&1.option_id, &1.answer}))

    ~H"""
    <section id="open-poll-answers" class="p-4 rounded-lg bg-gray-100 flex flex-col gap-2">
      <h2 class="font-semibold">{@response.name}</h2>
      <ul class="flex flex-col gap-1">
        <li :for={option <- @poll.options} class="flex gap-2">
          <% answer = @answers[option.id] %>
          <span
            class={[
              "inline-flex w-7 shrink-0 self-start justify-center rounded",
              answer_cell_class(answer)
            ]}
            aria-hidden="true"
          >
            {answer_symbol(answer)}
          </span>
          <span>
            {KeilaWeb.PollView.labelled(format_option(option, @poll), answer_label(answer))}
          </span>
        </li>
      </ul>
    </section>
    """
  end

  attr :url, :string, required: true

  @doc "The personal link with a button to copy it, which appears only with its script."
  def personal_link(assigns) do
    ~H"""
    <div class="flex flex-col gap-1" data-copy-link data-copied={dgettext("polls", "Copied")}>
      <label for="open-poll-link" class="font-semibold">
        {dgettext("polls", "Your personal link")}
      </label>
      <div class="flex flex-col sm:!flex-nowrap sm:flex-row gap-2">
        <input
          type="text"
          id="open-poll-link"
          value={@url}
          readonly
          class="border-2 border-gray-300 rounded p-2 min-h-[2.75rem] text-base w-full min-w-0"
        />
        <%!-- Hidden around the button: its own class would show it again --%>
        <div hidden class="shrink-0" data-copy-button>
          <button type="button" class="button w-full min-h-[2.75rem] justify-center">
            {dgettext("polls", "Copy link")}
          </button>
        </div>
      </div>
      <p role="status" class="text-sm text-gray-700"></p>
    </div>
    """
  end

  # ---------------------------------------------------------------------------
  # Messages
  # ---------------------------------------------------------------------------

  attr :error, :any, required: true
  attr :again, :any, default: []

  @doc "A message about something that was not saved, reached through `#message`."
  def error_box(assigns) do
    ~H"""
    <div
      id="message"
      tabindex="-1"
      role="alert"
      class="p-3 bg-red-100 rounded flex flex-col gap-1"
    >
      <p>{error_text(@error)}</p>
      <p :if={@error in [:no_name, :invalid_name]}>
        <a href="#open-poll-name" class="underline inline-flex items-center min-h-[2.75rem]">
          {dgettext("polls", "Go to the name")}
        </a>
      </p>
      <p :if={@error in email_errors()}>
        <a href="#open-poll-email" class="underline inline-flex items-center min-h-[2.75rem]">
          {dgettext("polls", "Go to the email address")}
        </a>
      </p>
      <p :if={first = Enum.at(@again, 0)}>
        <a
          href={"#poll-date-#{first}"}
          class="underline inline-flex items-center min-h-[2.75rem]"
        >
          {dgettext("polls", "Go to the first marked date")}
        </a>
      </p>
    </div>
    """
  end

  @doc "What a person is told about an answer that was not saved."
  @spec error_text(atom()) :: String.t()
  def error_text(:no_name), do: dgettext("polls", "Please enter a name or initials.")

  def error_text(:invalid_name),
    do:
      dgettext(
        "polls",
        "Please enter only a name or initials, at most 100 characters, without the signs < > / : @."
      )

  def error_text(:no_email),
    do: dgettext("polls", "Please enter the email address, or remove the ticks for the emails.")

  def error_text(:invalid_email), do: dgettext("polls", "Please check the email address.")

  def error_text(:no_purpose),
    do:
      dgettext(
        "polls",
        "Please tick what we may send you, or leave the email address empty."
      )

  def error_text(:no_sender),
    do:
      dgettext(
        "polls",
        "This poll cannot send emails any more. Please send your answer again without an address. Nothing was saved."
      )

  def error_text(:dates_changed),
    do:
      dgettext(
        "polls",
        "The poll has been changed in the meantime. Please check your answers and send them again. Nothing was saved."
      )

  def error_text(:terms_changed),
    do:
      dgettext(
        "polls",
        "The end of the poll, the time until deletion or whether numbers are shown has been changed in the meantime. Please read the details again and send your answer once more. Nothing was saved."
      )

  def error_text(:details_changed),
    do:
      dgettext(
        "polls",
        "The title, the place or the description of the poll has been changed in the meantime. Please read them again and send your answer once more. Nothing was saved."
      )

  def error_text(:expired),
    do:
      dgettext(
        "polls",
        "The form was open for too long. Please send it again. Nothing was saved."
      )

  def error_text(:too_many),
    do:
      dgettext(
        "polls",
        "There are a lot of requests at the moment. Please try again in a few minutes. Nothing was saved."
      )

  def error_text(:other_answer),
    do:
      dgettext(
        "polls",
        "Another answer is now open in this browser. Nothing was changed. Please open your personal link again."
      )

  def error_text(:not_saved), do: dgettext("polls", "Nothing was saved.")
  def error_text(_), do: dgettext("polls", "Your answers could not be saved.")

  # ---------------------------------------------------------------------------

  @doc "The latest end of the poll, with the time."
  def end_text(poll), do: Emails.format_datetime(Open.ended_at(poll), poll.time_zone)

  @doc "The day on which the answers are deleted."
  def deletion_text(poll, settings) do
    poll
    |> Open.delete_after(settings)
    |> DateTime.shift_zone!(poll.time_zone)
    |> Calendar.strftime("%d.%m.%Y")
  end
end
