defmodule KeilaWeb.Api.Schemas.EventsEvent do
  @moduledoc """
  OpenAPI properties of events (ADR 0012).
  """

  @properties %{
    id: %{type: :string, description: "Event ID", example: "nev_12345"},
    type_id: %{
      type: :string,
      nullable: true,
      description: "Event type. On create, its defaults fill the fields that are not given.",
      example: "nevt_12345"
    },
    title: %{type: :string, example: "Monthly meeting"},
    description: %{type: :string, nullable: true, example: "Agenda: budget, summer party."},
    location: %{type: :string, nullable: true, example: "Club house"},
    external_url: %{type: :string, nullable: true, example: "https://example.org/meeting"},
    online_meeting_url: %{
      type: :string,
      nullable: true,
      description: "Link to an online meeting. Only https links are accepted.",
      example: "https://example.org/meet/monthly"
    },
    meeting_point: %{type: :string, nullable: true, example: "Station, 8:30"},
    external_organiser: %{type: :string, nullable: true},
    invitation_text: %{type: :string, nullable: true},
    access_code: %{
      type: :string,
      nullable: true,
      description: "Entry code of the room",
      example: "4711"
    },
    access_code_in_emails: %{type: :boolean, example: true},
    signatur: %{type: :string, nullable: true, example: "board"},
    starts_at: %{type: :utc_datetime, example: "2027-01-14T18:30:00Z"},
    ends_at: %{type: :utc_datetime, nullable: true, example: "2027-01-14T20:30:00Z"},
    time_zone: %{type: :string, example: "Europe/Luxembourg"},
    all_day: %{type: :boolean, example: false},
    reply_mode: %{
      type: :string,
      enum: ["opt_in", "opt_out", "explicit", "info"],
      description: "Can be changed only while no invitations have been sent.",
      example: "opt_in"
    },
    allow_maybe: %{type: :boolean, example: false},
    reply_deadline: %{type: :utc_datetime, nullable: true, example: "2027-01-12T18:30:00Z"},
    change_deadline: %{type: :utc_datetime, nullable: true},
    capacity: %{type: :integer, nullable: true, example: 40},
    max_guests: %{type: :integer, example: 0},
    waitlist_enabled: %{type: :boolean, example: false},
    language: %{type: :string, nullable: true, example: "de"},
    sender_id: %{type: :string, nullable: true, example: "nms_12345"},
    template_id: %{type: :string, nullable: true, example: "ntpl_12345"},
    series_id: %{type: :string, nullable: true, description: "Read only"},
    occurrence_date: %{
      type: :string,
      nullable: true,
      description: "Read only. Date of a series occurrence."
    },
    state: %{
      type: :string,
      enum: ["draft", "published", "cancelled", "archived"],
      description: "Read only. Events created through the API are drafts.",
      example: "draft"
    },
    version: %{
      type: :integer,
      description: "Read only. Increases with changes participants are told about.",
      example: 1
    },
    invitations_sent_at: %{type: :utc_datetime, nullable: true, description: "Read only"},
    cancelled_at: %{type: :utc_datetime, nullable: true, description: "Read only"},
    inserted_at: %{type: :utc_datetime, example: "2026-12-11T09:00:00Z"},
    updated_at: %{type: :utc_datetime, example: "2026-12-11T09:00:00Z"}
  }

  @updatable [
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
    :starts_at,
    :ends_at,
    :time_zone,
    :all_day,
    :reply_mode,
    :allow_maybe,
    :reply_deadline,
    :change_deadline,
    :capacity,
    :max_guests,
    :waitlist_enabled,
    :language,
    :sender_id,
    :template_id
  ]

  def properties, do: @properties
  def updatable, do: @updatable
  def creatable, do: [:type_id | @updatable]
end

defmodule KeilaWeb.Api.Schemas.EventsEvent.Response do
  use KeilaWeb.Api.Schema

  @properties KeilaWeb.Api.Schemas.EventsEvent.properties()
  build_open_api_schema(@properties)
end

defmodule KeilaWeb.Api.Schemas.EventsEvent.IndexResponse do
  use KeilaWeb.Api.Schema

  @properties KeilaWeb.Api.Schemas.EventsEvent.properties()
  build_open_api_schema(@properties, list: true, with_pagination: true)
end

defmodule KeilaWeb.Api.Schemas.EventsEvent.CreateParams do
  use KeilaWeb.Api.Schema

  @properties KeilaWeb.Api.Schemas.EventsEvent.properties()
  @allowed KeilaWeb.Api.Schemas.EventsEvent.creatable()
  build_open_api_schema(@properties, only: @allowed, required: [:title, :starts_at])
end

defmodule KeilaWeb.Api.Schemas.EventsEvent.UpdateParams do
  use KeilaWeb.Api.Schema

  @properties KeilaWeb.Api.Schemas.EventsEvent.properties()
  @allowed KeilaWeb.Api.Schemas.EventsEvent.updatable()
  build_open_api_schema(@properties, only: @allowed)
end
