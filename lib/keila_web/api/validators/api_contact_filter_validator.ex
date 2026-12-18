defmodule KeilaWeb.Api.ContactFilterValidator do
  @moduledoc """
  OpenApiSpex cast module for casting JSON string to Map.
  """

  def cast(ctx = %{value: value}) do
    # Eventletter: only a filter that can be applied
    with {:ok, json} when is_map(json) <- Jason.decode(value),
         true <- Keila.Contacts.Query.valid_opts?(filter: json) do
      {:ok, json}
    else
      _ -> OpenApiSpex.Cast.error(ctx, {:invalid_type, :object})
    end
  end
end
