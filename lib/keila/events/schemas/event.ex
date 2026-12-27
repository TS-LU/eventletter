defmodule Keila.Events.Event do
  @moduledoc """
  One event occurrence with its settings and lifecycle state.

  Times are stored in UTC together with the time zone the organiser chose.
  `version` increases with every change that participants should be told
  about; notifications record the version they were created for.
  """
  use Keila.Schema, prefix: "ev"

  @reply_modes Enum.with_index([:opt_in, :opt_out, :explicit, :open, :info])
  @visibilities Enum.with_index([:invited, :public])
  @states Enum.with_index([:draft, :published, :cancelled, :archived])

  @doc false
  def reply_modes, do: @reply_modes

  schema "events_events" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:type, Keila.Events.EventType, type: Keila.Events.EventType.Id)
    belongs_to(:sender, Keila.Mailings.Sender, type: Keila.Mailings.Sender.Id)
    belongs_to(:template, Keila.Templates.Template, type: Keila.Templates.Template.Id)
    belongs_to(:series, Keila.Events.Series, type: Keila.Events.Series.Id)
    field(:occurrence_date, :date)

    field(:title, :string)
    field(:description, :string)
    field(:location, :string)
    field(:external_url, :string)
    field(:online_meeting_url, :string)
    field(:meeting_point, :string)
    field(:external_organiser, :string)
    field(:invitation_text, :string)
    field(:access_code, :string)
    field(:access_code_in_emails, :boolean, default: true)
    field(:signatur, :string)
    field(:starts_at, :utc_datetime)
    field(:ends_at, :utc_datetime)
    field(:time_zone, :string, default: "Europe/Luxembourg")
    field(:all_day, :boolean, default: false)

    field(:reply_mode, Ecto.Enum, values: @reply_modes, default: :opt_in)
    field(:allow_maybe, :boolean, default: false)
    field(:visibility, Ecto.Enum, values: @visibilities, default: :invited)
    field(:reply_deadline, :utc_datetime)
    field(:change_deadline, :utc_datetime)
    field(:capacity, :integer)
    field(:max_guests, :integer, default: 0)
    field(:waitlist_enabled, :boolean, default: false)
    field(:language, :string)
    # Questions with the reply and names of guests (ADR 0044)
    field(:ask_guest_names, :boolean, default: false)
    embeds_many(:questions, Keila.Events.Question, on_replace: :delete)

    field(:state, Ecto.Enum, values: @states, default: :draft)
    field(:version, :integer, default: 1)
    field(:invitations_sent_at, :utc_datetime)
    field(:cancelled_at, :utc_datetime)

    has_many(:participants, Keila.Events.Participant)
    has_many(:attachments, Keila.Events.Attachment)

    # Address of the registration page, see `Keila.PublicAddress`
    field :public_key, :string, read_after_writes: true
    field :id_address, :boolean

    timestamps()
  end

  @content_fields [
    :title,
    :description,
    :location,
    :external_url,
    :online_meeting_url,
    :meeting_point,
    :external_organiser,
    :invitation_text,
    :access_code,
    :access_code_in_emails,
    :signatur,
    :template_id,
    :starts_at,
    :ends_at,
    :time_zone,
    :all_day,
    :visibility,
    :allow_maybe,
    :reply_deadline,
    :change_deadline,
    :capacity,
    :max_guests,
    :waitlist_enabled,
    :language,
    :ask_guest_names,
    :sender_id
  ]

  @max_questions 5

  @doc "How many questions an event can ask."
  def max_questions, do: @max_questions

  # Fields whose change is relevant for participants and bumps `version`.
  @notify_fields [
    :title,
    :location,
    :starts_at,
    :ends_at,
    :time_zone,
    :all_day,
    :external_url,
    :online_meeting_url,
    :meeting_point,
    :access_code
  ]

  @doc false
  def notify_fields, do: @notify_fields

  @spec creation_changeset(t(), map()) :: Ecto.Changeset.t(t())
  def creation_changeset(struct \\ %__MODULE__{}, params) do
    struct
    |> cast(params, [:project_id, :type_id, :reply_mode | @content_fields])
    |> cast_questions()
    |> validate_required([:project_id])
    |> validate_common()
    |> validate_assoc_project(:type, Keila.Events.EventType)
  end

  @doc """
  Changeset for edits by organisers. The reply mode can only be changed
  while no invitations have been sent. A later attempt to change it is an
  error; sending the current value again is allowed.
  """
  @spec update_changeset(t(), map()) :: Ecto.Changeset.t(t())
  def update_changeset(%__MODULE__{} = struct, params) do
    struct
    |> cast(params, [:reply_mode | @content_fields])
    |> cast_questions()
    |> validate_reply_mode_unchanged()
    |> validate_common()
    |> maybe_bump_version()
  end

  # Rows of the form that were left empty are no questions.
  defp cast_questions(changeset) do
    params = changeset.params || %{}

    case Map.fetch(params, "questions") do
      {:ok, rows} ->
        rows =
          rows
          |> ordered_rows()
          |> Enum.filter(&is_map/1)
          |> Enum.reject(&(String.trim(to_string(&1["label"] || &1[:label])) == ""))

        %{changeset | params: Map.put(params, "questions", rows)}
        |> cast_embed(:questions)
        |> validate_length(:questions, max: @max_questions)

      :error ->
        changeset
    end
  end

  # The form sends a map with the row numbers as keys.
  defp ordered_rows(rows) when is_list(rows), do: rows

  defp ordered_rows(rows) when is_map(rows),
    do: rows |> Enum.sort_by(fn {key, _} -> row_number(key) end) |> Enum.map(&elem(&1, 1))

  defp ordered_rows(_), do: []

  defp row_number(key) do
    case Integer.parse(to_string(key)) do
      {number, ""} -> number
      _ -> 0
    end
  end

  defp validate_reply_mode_unchanged(changeset) do
    if changeset.data.invitations_sent_at && Map.has_key?(changeset.changes, :reply_mode) do
      add_error(changeset, :reply_mode, "cannot be changed after invitations were sent")
    else
      changeset
    end
  end

  @doc """
  Returns `true` once the event is over: after `ends_at`, or without an end
  time after the end of the start day in the event's time zone.
  """
  @spec ended?(t(), DateTime.t()) :: boolean()
  def ended?(%__MODULE__{} = event, now \\ DateTime.utc_now()) do
    DateTime.compare(now, end_time(event)) == :gt
  end

  defp end_time(%__MODULE__{ends_at: %DateTime{} = ends_at}), do: ends_at

  defp end_time(%__MODULE__{starts_at: starts_at, time_zone: time_zone}) do
    with {:ok, local} <- DateTime.shift_zone(starts_at, time_zone),
         {:ok, end_of_day} <-
           DateTime.new(DateTime.to_date(local), ~T[23:59:59], time_zone) do
      end_of_day
    else
      _ -> DateTime.add(starts_at, 24 * 3600, :second)
    end
  end

  @spec state_changeset(t(), atom()) :: Ecto.Changeset.t(t())
  def state_changeset(struct, state) do
    change(struct, state: state)
  end

  defp validate_common(changeset) do
    changeset
    |> validate_required([:title, :starts_at, :time_zone, :reply_mode])
    |> validate_length(:title, max: 255)
    |> validate_length(:location, max: 255)
    |> validate_length(:meeting_point, max: 255)
    |> validate_length(:external_organiser, max: 255)
    |> validate_length(:external_url, max: 2000)
    |> validate_length(:invitation_text, max: 20_000)
    |> validate_length(:access_code, max: 64)
    |> validate_format(:external_url, ~r{^https?://},
      message: "must start with http:// or https://"
    )
    |> Keila.Events.OnlineMeeting.validate()
    |> validate_number(:capacity, greater_than: 0)
    |> default_guests_of_open_registration()
    |> validate_required([:max_guests])
    |> validate_number(:max_guests, greater_than_or_equal_to: 0, less_than_or_equal_to: 20)
    |> validate_inclusion(:reply_mode, [:opt_in, :opt_out, :explicit, :info],
      message: "is not available yet"
    )
    |> validate_time_zone()
    |> validate_ends_after_start()
    |> validate_deadline_before_start(:reply_deadline)
    |> validate_deadline_before_start(:change_deadline)
    |> validate_maybe_mode()
    |> Keila.Events.EventType.validate_signatur()
    |> validate_assoc_project(:sender, Keila.Mailings.Sender)
    |> validate_assoc_project(:template, Keila.Templates.Template)
  end

  # An event opened to everyone lets people bring three guests unless the
  # organiser entered a number.
  defp default_guests_of_open_registration(changeset) do
    if get_change(changeset, :visibility) == :public and
         (changeset.params || %{})["max_guests"] in [nil, ""],
       do: put_change(changeset, :max_guests, 3),
       else: changeset
  end

  defp validate_time_zone(changeset) do
    validate_change(changeset, :time_zone, fn :time_zone, tz ->
      case DateTime.now(tz) do
        {:ok, _} -> []
        {:error, _} -> [time_zone: "is not a known time zone"]
      end
    end)
  end

  defp validate_ends_after_start(changeset) do
    starts_at = get_field(changeset, :starts_at)
    ends_at = get_field(changeset, :ends_at)

    if starts_at && ends_at && DateTime.compare(ends_at, starts_at) == :lt do
      add_error(changeset, :ends_at, "must be after the start")
    else
      changeset
    end
  end

  defp validate_deadline_before_start(changeset, field) do
    starts_at = get_field(changeset, :starts_at)
    deadline = get_field(changeset, field)

    if starts_at && deadline && DateTime.compare(deadline, starts_at) == :gt do
      add_error(changeset, field, "must be before the start")
    else
      changeset
    end
  end

  defp validate_maybe_mode(changeset) do
    if get_field(changeset, :allow_maybe) && get_field(changeset, :reply_mode) != :explicit do
      put_change(changeset, :allow_maybe, false)
    else
      changeset
    end
  end

  defp maybe_bump_version(changeset) do
    if changeset.valid? and Enum.any?(@notify_fields, &Map.has_key?(changeset.changes, &1)) do
      put_change(changeset, :version, get_field(changeset, :version) + 1)
    else
      changeset
    end
  end
end
