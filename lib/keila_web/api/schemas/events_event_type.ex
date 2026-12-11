defmodule KeilaWeb.Api.Schemas.EventsEventType do
  @moduledoc """
  OpenAPI properties of event types (ADR 0012).
  """

  @reply_modes ["opt_in", "opt_out", "explicit", "info"]

  @properties %{
    id: %{type: :string, description: "Event type ID", example: "nevt_12345"},
    name: %{type: :string, example: "Monthly meeting"},
    reply_mode: %{
      type: :string,
      enum: @reply_modes,
      description: "How invited people reply. Copied into new events of this type.",
      example: "opt_in"
    },
    allow_maybe: %{type: :boolean, description: "Offer a \"maybe\" answer", example: false},
    reply_deadline_hours: %{
      type: :integer,
      nullable: true,
      description: "Reply deadline in hours before the start of the event",
      example: 48
    },
    language: %{type: :string, nullable: true, description: "Email language", example: "de"},
    sender_id: %{type: :string, nullable: true, example: "nms_12345"},
    template_id: %{type: :string, nullable: true, example: "ntpl_12345"},
    signatur: %{
      type: :string,
      nullable: true,
      description: "Key passed to the email template as `{{ signatur }}`",
      example: "board"
    },
    inserted_at: %{type: :utc_datetime, example: "2026-12-11T09:00:00Z"},
    updated_at: %{type: :utc_datetime, example: "2026-12-11T09:00:00Z"}
  }

  @writable [
    :name,
    :reply_mode,
    :allow_maybe,
    :reply_deadline_hours,
    :language,
    :sender_id,
    :template_id,
    :signatur
  ]

  def properties, do: @properties
  def writable, do: @writable
end

defmodule KeilaWeb.Api.Schemas.EventsEventType.Response do
  use KeilaWeb.Api.Schema

  @properties KeilaWeb.Api.Schemas.EventsEventType.properties()
  build_open_api_schema(@properties)
end

defmodule KeilaWeb.Api.Schemas.EventsEventType.IndexResponse do
  use KeilaWeb.Api.Schema

  @properties KeilaWeb.Api.Schemas.EventsEventType.properties()
  build_open_api_schema(@properties, list: true, with_pagination: true)
end

defmodule KeilaWeb.Api.Schemas.EventsEventType.CreateParams do
  use KeilaWeb.Api.Schema

  @properties KeilaWeb.Api.Schemas.EventsEventType.properties()
  @writable KeilaWeb.Api.Schemas.EventsEventType.writable()
  build_open_api_schema(@properties, only: @writable, required: [:name])
end

defmodule KeilaWeb.Api.Schemas.EventsEventType.UpdateParams do
  use KeilaWeb.Api.Schema

  @properties KeilaWeb.Api.Schemas.EventsEventType.properties()
  @writable KeilaWeb.Api.Schemas.EventsEventType.writable()
  build_open_api_schema(@properties, only: @writable)
end
