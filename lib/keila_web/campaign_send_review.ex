defmodule KeilaWeb.CampaignSendReview do
  @moduledoc """
  The overview shown before a campaign is sent or scheduled: what is about to
  go out and to whom.

  It is read from the database with the edits of the open editor on top, so a
  change made elsewhere is seen as well. The editor keeps the review it has
  shown and compares it with a new one on confirmation. Only numbers of the
  recipients reach the page; which contacts they are is compared as a digest.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.{Contacts, Mailings, Templates}
  alias Keila.Mailings.{Campaign, CampaignAttachments, CampaignAudience}

  defstruct [
    :subject,
    :sender,
    :type,
    :layout,
    :segment_id,
    :segment_name,
    :segment_problem,
    :audience,
    attachments: [],
    fingerprint: %{},
    changed: []
  ]

  @type t :: %__MODULE__{}

  @doc "Reads what `campaign` would send now, with `params` of the editor applied."
  @spec build(Campaign.t(), map()) :: t()
  def build(%Campaign{id: id, project_id: project_id} = opened, params) do
    # Deleted meanwhile: what the editor has is shown, saving it fails
    campaign = Mailings.get_project_campaign(project_id, id) || opened

    campaign =
      campaign |> Campaign.preview_changeset(params) |> Ecto.Changeset.apply_changes()

    sender = campaign.sender_id && Mailings.get_project_sender(project_id, campaign.sender_id)

    template =
      campaign.template_id && Templates.get_project_template(project_id, campaign.template_id)

    {segment, problem} = segment(project_id, campaign.segment_id)
    audience = if is_nil(problem), do: CampaignAudience.breakdown(project_id, segment)
    attachments = CampaignAttachments.list(campaign)

    %__MODULE__{
      subject: campaign.subject,
      sender: sender,
      type: campaign.settings && campaign.settings.type,
      layout: template && template.name,
      segment_id: campaign.segment_id,
      segment_name: segment && segment.name,
      segment_problem: problem,
      audience: audience,
      attachments: attachments,
      fingerprint: fingerprint(campaign, sender, template, segment, audience, attachments)
    }
  end

  @doc """
  Compares the review the user confirmed with the one of now. `:ok` when both
  show the same and nothing stops the sending. Otherwise the new review, with
  the rows that differ marked.
  """
  @spec confirm(t() | nil, t()) :: :ok | {:check_again, t()}
  def confirm(nil, %__MODULE__{} = current), do: {:check_again, current}

  def confirm(%__MODULE__{fingerprint: shown}, %__MODULE__{} = current) do
    changed = for {row, value} <- current.fingerprint, shown[row] != value, do: row

    if changed == [] and blockers(current) == [],
      do: :ok,
      else: {:check_again, %{current | changed: changed}}
  end

  @doc "What keeps the campaign from being sent."
  @spec blockers(t()) :: [atom()]
  def blockers(%__MODULE__{} = review) do
    [
      is_nil(review.sender) && :sender,
      blank?(review.subject) && :subject,
      review.segment_problem,
      review.audience && review.audience.count == 0 && :recipients
    ]
    |> Enum.filter(& &1)
  end

  @doc "The number of recipients, or 0 when the contact group cannot be read."
  def count(%__MODULE__{audience: nil}), do: 0
  def count(%__MODULE__{audience: %{count: count}}), do: count

  defp blank?(value), do: is_nil(value) or String.trim(value) == ""

  # Read again: the group may have been changed or deleted since the page was
  # opened. A group that is gone must never turn into "all contacts".
  defp segment(_project_id, nil), do: {nil, nil}

  defp segment(project_id, segment_id) do
    case Contacts.get_project_segment(project_id, segment_id) do
      nil ->
        {nil, :segment_missing}

      segment ->
        if Contacts.Query.valid_opts?(filter: segment.filter || %{}),
          do: {segment, nil},
          else: {segment, :segment_broken}
    end
  end

  defp fingerprint(campaign, sender, template, segment, audience, attachments) do
    %{
      sender:
        sender &&
          Map.take(sender, [:id, :from_name, :from_email, :reply_to_name, :reply_to_email]),
      recipients: {campaign.segment_id, segment && segment.filter, audience && audience.digest},
      subject: campaign.subject,
      content:
        digest({
          Map.take(campaign, [
            :preview_text,
            :text_body,
            :html_body,
            :mjml_body,
            :json_body,
            :data,
            :template_id
          ]),
          campaign.settings && Map.from_struct(campaign.settings),
          template && Map.take(template, [:body, :styles, :updated_at])
        }),
      attachments: Enum.map(attachments, &{&1.id, &1.filename, &1.byte_size})
    }
  end

  defp digest(term), do: :crypto.hash(:sha256, :erlang.term_to_binary(term, [:deterministic]))

  # ---------------------------------------------------------------------------
  # Page
  # ---------------------------------------------------------------------------

  attr :review, __MODULE__, required: true
  attr :mode, :string, required: true, values: ["send", "schedule"]

  @doc "The rows of the overview."
  def overview(assigns) do
    ~H"""
    <p
      :if={@review.changed != []}
      class="border border-amber-500 rounded p-3 mt-4"
      role="alert"
      data-test="review-changed"
    >
      {dgettext(
        "eventletter",
        "Something has changed since you opened this. Check the marked rows and confirm again."
      )}
    </p>

    <dl class="mt-4 border-t border-gray-700" data-test={"review-#{@mode}"}>
      <.row
        review={@review}
        row={:sender}
        label={dgettext("eventletter", "Sender")}
        change={dgettext("eventletter", "Change sender")}
        action={open_settings("campaign-settings_sender_id")}
      >
        <%= if @review.sender do %>
          {Mailings.sender_from_line(@review.sender)}
        <% else %>
          <span class="text-red-400">{dgettext("eventletter", "No sender chosen.")}</span>
        <% end %>
      </.row>

      <.row
        review={@review}
        row={:recipients}
        label={dgettext("eventletter", "Recipients")}
        change={dgettext("eventletter", "Change recipients")}
        action={open_settings("campaign-settings_segment_id")}
      >
        <.recipients review={@review} />
      </.row>

      <.row
        review={@review}
        row={:subject}
        label={dgettext("eventletter", "Subject")}
        change={dgettext("eventletter", "Change subject")}
        action={close_and_show("campaign_subject")}
      >
        <%= if blank?(@review.subject) do %>
          <span class="text-red-400">{dgettext("eventletter", "No subject yet.")}</span>
        <% else %>
          {@review.subject}
        <% end %>
      </.row>

      <.row
        review={@review}
        row={:content}
        label={dgettext("eventletter", "Content")}
        change={dgettext("eventletter", "Change content")}
        action={close_and_show("campaign")}
      >
        {type_label(@review.type)}<span :if={@review.layout}> · {@review.layout}</span>
      </.row>

      <.row
        review={@review}
        row={:attachments}
        label={dgettext("eventletter", "Attachments")}
        change={dgettext("eventletter", "Change attachments")}
        action={close_and_show("campaign-attachments")}
      >
        <%= if @review.attachments == [] do %>
          {dgettext("eventletter", "None")}
        <% else %>
          <span :for={attachment <- @review.attachments} class="block">{attachment.filename}</span>
        <% end %>
      </.row>

      <div :if={@mode == "send"} class={row_class()}>
        <dt class="text-sm text-gray-400">{dgettext("eventletter", "When")}</dt>
        <dd class="col-span-2 sm:col-span-1">{dgettext("eventletter", "Immediately")}</dd>
      </div>
    </dl>

    <button
      type="button"
      class="button button--text underline mt-2"
      @click.prevent="$dispatch('x-show', { dialog: 'preview' })"
    >
      {dgettext("eventletter", "Send a test email")}
    </button>
    """
  end

  @doc "Shown until the server has read the overview, or after a reconnect."
  def pending(assigns) do
    ~H"""
    <p class="mt-4 text-gray-400" role="status">
      {dgettext("eventletter", "Reading sender and recipients…")}
      <button type="button" class="underline" phx-click="review">
        {dgettext("eventletter", "Read again")}
      </button>
    </p>
    """
  end

  attr :blockers, :list, required: true

  @doc "Why the button below is locked."
  def blocked_note(assigns) do
    ~H"""
    <ul :if={@blockers != []} class="text-red-400 mb-3" data-test="review-blocked">
      <li :for={blocker <- @blockers}>{blocker_text(blocker)}</li>
    </ul>
    """
  end

  defp blocker_text(:sender), do: dgettext("eventletter", "Choose a sender first.")
  defp blocker_text(:subject), do: dgettext("eventletter", "Enter a subject first.")

  defp blocker_text(:recipients),
    do: dgettext("eventletter", "Nobody would receive this campaign.")

  defp blocker_text(:segment_missing),
    do: dgettext("eventletter", "Choose another contact group first.")

  defp blocker_text(:segment_broken),
    do: dgettext("eventletter", "Correct the rules of the contact group first.")

  attr :review, __MODULE__, required: true

  defp recipients(%{review: %{segment_problem: :segment_missing}} = assigns) do
    ~H"""
    <span class="text-red-400">
      {dgettext("eventletter", "The chosen contact group was deleted.")}
    </span>
    """
  end

  defp recipients(%{review: %{segment_problem: :segment_broken}} = assigns) do
    ~H"""
    <span class="text-red-400">
      {dgettext("eventletter", "The rules of the group %{group} cannot be read.",
        group: @review.segment_name
      )}
    </span>
    """
  end

  defp recipients(assigns) do
    ~H"""
    <span
      class={["block text-2xl", @review.audience.count == 0 && "text-red-400"]}
      data-test="review-count"
    >
      {dngettext("eventletter", "%{count} person", "%{count} people", @review.audience.count)}
    </span>
    <span class="block">
      {if @review.segment_name,
        do: dgettext("eventletter", "Group: %{group}", group: @review.segment_name),
        else: dgettext("eventletter", "All contacts")}
    </span>
    <span :if={left_out(@review.audience) != []} class="block text-sm text-gray-400">
      {dgettext("eventletter", "Not included: %{list}",
        list: Enum.join(left_out(@review.audience), " · ")
      )}
    </span>
    """
  end

  defp left_out(audience) do
    [
      audience.unsubscribed > 0 &&
        dngettext(
          "eventletter",
          "%{count} unsubscribed contact",
          "%{count} unsubscribed contacts",
          audience.unsubscribed
        ),
      audience.unreachable > 0 &&
        dngettext(
          "eventletter",
          "%{count} unreachable contact",
          "%{count} unreachable contacts",
          audience.unreachable
        ),
      audience.registrants > 0 &&
        dngettext(
          "eventletter",
          "%{count} only registered for events",
          "%{count} only registered for events",
          audience.registrants
        )
    ]
    |> Enum.filter(& &1)
  end

  attr :review, __MODULE__, required: true
  attr :row, :atom, required: true
  attr :label, :string, required: true
  attr :change, :string, required: true, doc: "name of the button for screen readers"
  attr :action, :string, required: true
  slot :inner_block, required: true

  defp row(assigns) do
    assigns = assign(assigns, :changed?, assigns.row in assigns.review.changed)

    ~H"""
    <div class={row_class()} data-row={@row} data-changed={@changed?}>
      <dt class="text-sm text-gray-400">
        {@label}
        <strong :if={@changed?} class="block text-amber-400">
          {dgettext("eventletter", "changed")}
        </strong>
      </dt>
      <dd class="order-last col-span-2 min-w-0 [overflow-wrap:anywhere] sm:order-none sm:col-span-1">
        {render_slot(@inner_block)}
      </dd>
      <dd class="text-right">
        <button
          type="button"
          class="underline min-h-[2.75rem] sm:min-h-0"
          aria-label={@change}
          @click.prevent={@action}
        >
          {dgettext("eventletter", "Edit")}
        </button>
      </dd>
    </div>
    """
  end

  defp row_class,
    do:
      "grid grid-cols-[1fr_auto] sm:grid-cols-[7rem_1fr_auto] items-center sm:items-start gap-x-3 py-2 border-b border-gray-700"

  # The send and settings dialogs share `activeDialog`
  defp open_settings(field) do
    "$dispatch('x-show', { dialog: 'settings' }); " <>
      "setTimeout(() => document.getElementById('#{field}')?.focus(), 300)"
  end

  defp close_and_show(id) do
    "activeDialog = null; setTimeout(() => { const el = document.getElementById('#{id}'); " <>
      "el?.scrollIntoView({ block: 'center' }); el?.focus() }, 100)"
  end

  defp type_label(:markdown), do: gettext("Markdown")
  defp type_label(:text), do: gettext("Text only")
  defp type_label(:block), do: gettext("Block Editor")
  defp type_label(:mjml), do: gettext("MJML")
  defp type_label(:html), do: gettext("HTML")
  defp type_label(_), do: nil
end
