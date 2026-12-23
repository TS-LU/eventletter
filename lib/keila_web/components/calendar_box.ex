defmodule KeilaWeb.CalendarBox do
  @moduledoc """
  The box on the answer page of a date poll that compares the dates with the
  calendar of the invited person, and the line each date gets afterwards
  (ADR 0038). It belongs inside the form of the answers, so that what is chosen
  there stays. It works without JavaScript; the script only changes the button
  while the calendar is fetched.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Privacy
  alias Keila.Polls.CalendarLimit
  alias Keila.ProjectSettings.Settings

  attr :action, :string, required: true, doc: "Where the comparison is sent to"
  attr :project, Settings, required: true, doc: "Names the controller in the notice"
  attr :result, :map, default: nil, doc: "See `Keila.Polls.BusyTimes`"

  attr :message, :any,
    default: nil,
    doc: "`:empty`, `:consent`, `{:error, reason}` of a fetch or `{:form, text}`"

  attr :locked, :boolean, default: false, doc: "Shown but without function, as in the demo"

  def box(assigns) do
    assigns =
      assigns
      |> assign(:failed?, failed?(assigns.message, assigns.result))
      |> assign(:minutes, div(CalendarLimit.person_window(), 60_000))

    ~H"""
    <div id="kalender" tabindex="-1" class="flex flex-col gap-3 min-w-0">
      <div
        :if={@message || @result}
        id="calendar-message"
        role={if(@failed?, do: "alert", else: "status")}
        class={[
          "p-3 rounded flex flex-col gap-1",
          if(@failed?, do: "bg-red-100", else: "bg-blue-50 border border-blue-200")
        ]}
      >
        <.message message={@message} result={@result} />
      </div>

      <details
        id="calendar-box"
        open={@message != nil}
        class="border-2 border-gray-300 rounded-lg px-3 py-1 min-w-0"
      >
        <summary class="cursor-pointer font-semibold py-2.5 min-h-[2.75rem]">
          {if @result,
            do: dgettext("polls", "Compare again"),
            else: dgettext("polls", "Compare with my calendar")}
        </summary>
        <div class="flex flex-col gap-3 pb-2 min-w-0 [overflow-wrap:anywhere]">
          <p :if={@locked} class="p-3 bg-gray-100 rounded" data-test="calendar-locked">
            {dgettext("eventletter", "Locked in the demo.")}
          </p>
          <p :if={@result}>{dgettext("polls", "A new comparison replaces the notes.")}</p>
          <p>
            {dgettext(
              "polls",
              "Paste the subscription address of your calendar. You then see for each date whether something is already there."
            )}
          </p>
          <p id="calendar-notice">
            {dgettext(
              "polls",
              "We fetch your calendar once and compare it with the suggested dates. The whole calendar file is transferred, depending on the sharing also with titles, places and names. We only evaluate the details about times. The address, the calendar and the result are not stored. The organisers don’t see that you compared."
            )}
          </p>

          <label class="flex items-start gap-3 py-1 cursor-pointer">
            <input
              type="checkbox"
              name="calendar_consent"
              value="true"
              autocomplete="off"
              disabled={@locked}
              class="w-6 h-6 shrink-0"
              aria-invalid={@message == :consent && "true"}
              aria-describedby={@message == :consent && "calendar-message"}
            />
            <span>
              {dgettext(
                "polls",
                "I expressly consent that %{controller} fetches and evaluates my calendar once for this, even if it contains details about, for example, health, religion or political opinion. This is voluntary. I can answer without comparing and can withdraw my consent at any time for the future.",
                controller: @project.data_controller
              )}
            </span>
          </label>

          <div class="flex flex-col gap-1 min-w-0">
            <label for="calendar-url" class="font-semibold">
              {dgettext("polls", "Subscription address")}
            </label>
            <%!-- A grid: the style sheet lets every flex row with a button wrap --%>
            <div class="grid grid-cols-1 sm:grid-cols-[minmax(0,1fr)_auto] gap-2 min-w-0">
              <%!-- No value: the address is secret and never comes back into the page --%>
              <input
                type="text"
                inputmode="url"
                id="calendar-url"
                name="calendar_url"
                autocomplete="off"
                autocapitalize="off"
                spellcheck="false"
                placeholder={dgettext("polls", "https://… or webcal://…")}
                disabled={@locked}
                class={[
                  "border-2 rounded p-2 min-h-[2.75rem] text-base w-full min-w-0",
                  if(match?({:error, _}, @message), do: "!border-red-600", else: "border-gray-300")
                ]}
                aria-invalid={match?({:error, _}, @message) && "true"}
                aria-describedby={match?({:error, _}, @message) && "calendar-message"}
              />
              <button
                type="submit"
                formaction={@action <> "#kalender"}
                formnovalidate
                disabled={@locked}
                class="button button--large justify-center w-full sm:w-auto min-h-12"
                data-calendar-compare={dgettext("polls", "Comparing…")}
              >
                {dgettext("polls", "Compare")}
              </button>
            </div>
            <p class="text-sm text-gray-600">{dgettext("polls", "This can take a few seconds.")}</p>
            <p class="text-sm">
              {dgettext(
                "polls",
                "Only use a work calendar if your employer allows it. Don’t take a calendar that contains names of patients, clients or similarly confidential details."
              )}
            </p>
          </div>

          <.help />
          <.details_of_the_notice project={@project} minutes={@minutes} />
        </div>
      </details>
    </div>
    """
  end

  defp failed?(nil, _result), do: false
  defp failed?(:empty, _result), do: false
  defp failed?(_message, _result), do: true

  attr :message, :any, required: true
  attr :result, :map, required: true

  # After a comparison
  defp message(%{message: nil} = assigns) do
    states = Map.values(assigns.result.options)
    assigns = assign(assigns, :states, states)

    ~H"""
    <p>
      {cond do
        Enum.all?(@states, &(&1 == :unknown)) ->
          dgettext("polls", "The calendar could be read, but not compared with any date.")

        @result.empty? and Enum.all?(@states, &(&1 == :free)) ->
          dgettext(
            "polls",
            "Compared. The calendar has nothing on these days. Is it the right one? Your answers are not saved yet."
          )

        true ->
          dgettext(
            "polls",
            "Compared. The note is next to each date. Your answers are not saved yet."
          )
      end}
    </p>
    <p :if={Enum.any?(@states, &(&1 in [:all_day, :day_entry]))} class="text-sm">
      {dgettext("polls", "Whole-day entries can be a holiday or just a birthday.")}
    </p>
    """
  end

  defp message(%{message: :empty} = assigns) do
    ~H"""
    <p>
      {dgettext("polls", "To compare, paste the address. To save, choose “Save answers” below.")}
    </p>
    """
  end

  defp message(%{message: :consent} = assigns) do
    ~H"""
    <p class="font-semibold">{dgettext("polls", "Tick the consent first.")}</p>
    <p>{field_emptied()}</p>
    """
  end

  defp message(%{message: {:error, _reason}} = assigns) do
    ~H"""
    <p class="font-semibold">{error_text(elem(@message, 1))}</p>
    <p>{field_emptied()}</p>
    """
  end

  defp message(%{message: {:form, _text}} = assigns) do
    ~H"""
    <p>{elem(@message, 1)}</p>
    """
  end

  defp field_emptied,
    do: dgettext("polls", "For security reasons the field is empty again.")

  defp error_text(:bad_address),
    do:
      dgettext(
        "polls",
        "This is not a subscription address. It starts with https:// or webcal://."
      )

  defp error_text(:not_found),
    do: dgettext("polls", "There is no shared calendar at this address.")

  defp error_text(:not_a_calendar), do: dgettext("polls", "There is no calendar at this address.")
  defp error_text(:too_large), do: dgettext("polls", "The calendar is too large.")
  defp error_text(:busy), do: dgettext("polls", "Please try again in a few minutes.")

  # Also for a private address, a wrong certificate and a timeout: the text must
  # not tell them apart.
  defp error_text(_unreachable),
    do:
      dgettext(
        "polls",
        "The calendar could not be fetched. Check that it is the subscription address, not the address of the website. Calendars that can only be reached in your own network do not work."
      )

  defp help(assigns) do
    ~H"""
    <details id="calendar-help">
      <summary class="cursor-pointer underline py-2.5 min-h-[2.75rem]">
        {dgettext("polls", "Where do I find the address?")}
      </summary>
      <div class="flex flex-col gap-2 text-sm">
        <p>
          {dgettext(
            "polls",
            "If your calendar offers sharing without details, use that. The times are enough for comparing. The address is like a key to your calendar: only pass it on where you want to."
          )}
        </p>
        <ul class="list-disc pl-5 flex flex-col gap-1">
          <li>
            {dgettext(
              "polls",
              "Google Calendar on a computer: Settings, then your calendar, “Integrate calendar”: copy the “Secret address in iCal format”."
            )}
          </li>
          <li>
            {dgettext(
              "polls",
              "Outlook on the web: Settings, “Shared calendars”, “Publish a calendar”. Choose the level that only shows when you are busy and copy the ICS link."
            )}
          </li>
          <li>
            {dgettext(
              "polls",
              "iCloud on icloud.com/calendar: open the information of the calendar, switch on “Public Calendar” and copy the link. Everybody with the link can read the calendar."
            )}
          </li>
          <li>
            {dgettext(
              "polls",
              "Nextcloud: share the calendar with a link in the Calendar app and copy the subscription link, not the link to the web page."
            )}
          </li>
        </ul>
      </div>
    </details>
    """
  end

  attr :project, Settings, required: true
  attr :minutes, :integer, required: true

  # The second level of the privacy notice
  defp details_of_the_notice(assigns) do
    ~H"""
    <details id="calendar-privacy">
      <summary class="cursor-pointer underline py-2.5 min-h-[2.75rem]">
        {dgettext("polls", "More about this")}
      </summary>
      <div class="flex flex-col gap-2 text-sm">
        <p>
          {dgettext("polls", "The controller is %{details}.",
            details: Privacy.controller_line(@project)
          )}
          <span :if={@project.dpo_appointed}>
            {dgettext("polls", "Data protection officer: %{contact}.", contact: @project.dpo_contact)}
          </span>
        </p>
        <p>
          <strong>{dgettext("polls", "Purpose and legal basis.")}</strong>
          {dgettext(
            "polls",
            "We show you whether something is already in your calendar on the suggested dates. The legal basis is your consent (Art. 6(1)(a) and Art. 9(2)(a) GDPR). It applies to this one fetch only. Withdrawing it does not affect what happened before. After the comparison we have nothing left that we would have to delete."
          )}
        </p>
        <p>
          <strong>{dgettext("polls", "Other people.")}</strong>
          {dgettext(
            "polls",
            "If your calendar contains names or details of other people, they are transferred with it and discarded at once. We do not evaluate them. The legal basis is the legitimate interest in offering you the comparison (Art. 6(1)(f) GDPR)."
          )}
        </p>
        <p>
          <strong>{dgettext("polls", "Who learns something.")}</strong>
          {dgettext(
            "polls",
            "The provider of your calendar sees that our server fetched the address, and when. It learns neither your name nor the poll from us. Our privacy policy names the service providers that run the server and the connection for us."
          )}
        </p>
        <p>
          <strong>{dgettext("polls", "Duration.")}</strong>
          {dgettext(
            "polls",
            "The address and the calendar are in memory only during the fetch, at most about 15 seconds. So that nobody fetches too often, we count the attempts in memory for %{minutes} minutes.",
            minutes: @minutes
          )}
        </p>
        <p>
          <strong>{dgettext("polls", "Your rights.")}</strong>
          {dgettext(
            "polls",
            "You have the right of access, rectification, erasure, restriction of processing and data portability. You can complain to the supervisory authority: %{authority}.",
            authority: @project.supervisory_authority
          )}
        </p>
        <p class="border-2 border-gray-300 rounded p-2">
          <strong>{dgettext("polls", "Your right to object.")}</strong>
          {dgettext(
            "polls",
            "Where we process data because of a legitimate interest, you can object at any time on grounds relating to your particular situation. Write to %{contact}.",
            contact:
              if(@project.dpo_appointed,
                do: @project.dpo_contact,
                else: @project.data_controller_email
              )
          )}
        </p>
        <p>
          <a
            href={@project.privacy_url}
            class="underline inline-flex items-center min-h-[2.75rem]"
            target="_blank"
            rel="noopener noreferrer"
          >
            {dgettext("polls", "Privacy policy")}
          </a>
        </p>
      </div>
    </details>
    """
  end

  attr :state, :atom, required: true

  @doc """
  The line of one date. Screen readers get the same text with the name of the
  date (`state_text/1`), so it is hidden from them here.
  """
  def note(assigns) do
    ~H"""
    <p
      class={["flex items-center gap-2 text-gray-800", @state == :busy && "font-bold"]}
      data-calendar={@state}
      aria-hidden="true"
    >
      <span class={["calendar-mark", mark_class(@state)]}>{if @state == :unknown, do: "?"}</span>
      <span>{state_text(@state)}</span>
    </p>
    """
  end

  # Shapes, not characters: a tick would look like the answer "Yes".
  defp mark_class(:busy), do: "calendar-mark--full"
  defp mark_class(state) when state in [:all_day, :day_entry], do: "calendar-mark--half"
  defp mark_class(_), do: nil

  @doc "What the calendar says about a date."
  @spec state_text(Keila.Polls.BusyTimes.state()) :: String.t()
  def state_text(:busy), do: dgettext("polls", "Busy in your calendar")
  def state_text(:free), do: dgettext("polls", "Free in your calendar")
  def state_text(:all_day), do: dgettext("polls", "All-day entry in your calendar")
  def state_text(:day_entry), do: dgettext("polls", "Entry on this day")
  def state_text(:unknown), do: dgettext("polls", "Could not be compared for this date")
end
