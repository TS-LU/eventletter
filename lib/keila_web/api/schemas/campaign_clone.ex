defmodule KeilaWeb.Api.Schemas.MailingsCampaign.CloneParams do
  @moduledoc """
  Optional changes for the copy made by `POST /api/v1/campaigns/:id/actions/clone`
  (ADR 0010).
  """
  use KeilaWeb.Api.Schema

  @properties KeilaWeb.Api.Schemas.MailingsCampaign.properties()
  build_open_api_schema(@properties,
    only: [:subject, :segment_id, :sender_id],
    optional_data: true
  )
end
