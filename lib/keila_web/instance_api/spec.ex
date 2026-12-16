defmodule KeilaWeb.InstanceApi.Spec do
  @moduledoc "OpenAPI description of `/api/admin/v1`, apart from the one of the project API."

  def spec() do
    %{
      openapi: "3.0.3",
      info: %{title: "EventLetter instance interface", version: "1"},
      components: %{securitySchemes: %{instanceKey: %{type: "http", scheme: "bearer"}}},
      security: [%{instanceKey: []}],
      paths: %{
        "/api/admin/v1/status" => %{
          get: operation("State of the instance (right \"status\")", [], ["application/json"])
        },
        "/api/admin/v1/sending" => %{
          put:
            operation("Hold or release sending (right \"sending\")", [], ["application/json"])
            |> Map.put(:requestBody, sending_body())
        },
        "/api/admin/v1/maintenance" => %{
          put:
            operation("Maintenance mode (right \"maintenance\")", [], ["application/json"])
            |> Map.put(:requestBody, maintenance_body())
        },
        "/api/admin/v1/metrics" => %{
          get:
            operation(
              "Numbers without personal data (right \"metrics\")",
              [query("by", ["project"]), query("format", ["prometheus"])],
              ["application/json", "text/plain"]
            )
        }
      }
    }
  end

  defp sending_body() do
    %{
      required: true,
      content: %{
        "application/json" => %{
          schema: %{
            type: "object",
            required: ["state"],
            properties: %{
              state: %{type: "string", enum: ["held", "open"]},
              reason: %{type: "string", maxLength: 200},
              on_resume: %{
                type: "string",
                enum: ["keep_paused", "send_missed", "skip_missed"],
                default: "keep_paused"
              }
            }
          }
        }
      }
    }
  end

  defp maintenance_body() do
    %{
      required: true,
      content: %{
        "application/json" => %{
          schema: %{
            type: "object",
            required: ["enabled"],
            properties: %{
              enabled: %{type: "boolean"},
              message: %{type: "string", maxLength: 200},
              retry_after_seconds: %{type: "integer", minimum: 1, maximum: 86_400, default: 600}
            }
          }
        }
      }
    }
  end

  defp query(name, values),
    do: %{name: name, in: "query", required: false, schema: %{type: "string", enum: values}}

  defp operation(summary, parameters, types) do
    %{
      summary: summary,
      parameters: parameters,
      responses: %{
        "200" => %{description: "OK", content: Map.new(types, &{&1, %{}})},
        "401" => %{description: "No valid key"},
        "403" => %{description: "Missing right"},
        "429" => %{description: "Too many requests"},
        "503" => %{description: "Not available at the moment"}
      }
    }
  end
end
