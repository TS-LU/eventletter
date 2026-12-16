defmodule KeilaWeb.InstanceApi.Prometheus do
  @moduledoc "The numbers of `Keila.Operations.Metrics` in the Prometheus text format."

  def render(metrics) do
    [
      gauge("eventletter_projects", "Projects", [{[], metrics.projects}]),
      gauge("eventletter_users", "User accounts", [{[], metrics.users}]),
      gauge("eventletter_segments", "Groups", [{[], metrics.segments}]),
      gauge(
        "eventletter_contacts",
        "Contacts by status",
        for({status, n} <- metrics.contacts.by_status, do: {[status: status], n})
      ),
      gauge(
        "eventletter_campaigns",
        "Campaigns by state",
        for({state, n} <- metrics.campaigns, do: {[state: state], n})
      ),
      gauge(
        "eventletter_messages",
        "Emails sent and failed within a time span",
        for {result, spans} <- metrics.delivery, {span, n} <- spans do
          {[result: result, span: span], n}
        end
      ),
      gauge(
        "eventletter_jobs",
        "Jobs by queue and state",
        for(
          {queue, entry} <- metrics.queues,
          {state, n} <- entry,
          state != "oldest_age_seconds",
          do: {[queue: queue, state: state], n}
        )
      ),
      gauge("eventletter_database_bytes", "Size of the database", [
        {[], metrics.storage.database_bytes}
      ]),
      gauge("eventletter_file_bytes", "Size of the stored files", [
        {[], metrics.storage.file_bytes}
      ]),
      per_project(Map.get(metrics, :by_project, []))
    ]
    |> IO.iodata_to_binary()
  end

  defp per_project([]), do: []

  defp per_project(projects) do
    for {field, help} <- [
          contacts: "Contacts of a project",
          campaigns: "Campaigns of a project",
          sent_last_30_days: "Emails of a project sent in 30 days",
          file_bytes: "Size of the files of a project"
        ] do
      samples = for p <- projects, do: {[project: p.id, name: p.name], Map.fetch!(p, field)}
      gauge("eventletter_project_#{field}", help, samples)
    end
  end

  defp gauge(name, help, samples) do
    [
      "# HELP #{name} #{help}\n# TYPE #{name} gauge\n",
      for({labels, value} <- samples, do: [name, labels(labels), " ", to_string(value), "\n"])
    ]
  end

  defp labels([]), do: ""

  defp labels(labels) do
    inner =
      Enum.map_join(labels, ",", fn {key, value} -> ~s(#{key}="#{escape(to_string(value))}") end)

    "{" <> inner <> "}"
  end

  defp escape(value) do
    value
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
    |> String.replace("\n", "\\n")
  end
end
