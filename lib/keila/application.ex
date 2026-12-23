defmodule Keila.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application
  @env Mix.env()

  def start(_type, _args) do
    maybe_run_migrations()
    # Eventletter: export files a crash left behind hold personal data
    Keila.ProjectExport.cleanup_on_start()

    children =
      [
        # Start the Ecto repository
        Keila.Repo,
        # Eventletter: SENDING_START_HELD, before anything can send (ADR 0036)
        Keila.Operations.Sending,
        # Start the Telemetry supervisor
        KeilaWeb.Telemetry,
        # Start the PubSub system
        {Phoenix.PubSub, name: Keila.PubSub},
        # Start the Endpoint (http/https)
        KeilaWeb.Endpoint,
        # Liquid cache,
        Keila.Mailings.Renderer.LiquidCache,
        # Eventletter: counts for the brake of instance keys (ADR 0036)
        Keila.InstanceKeys.RateWindow,
        {Keila.Operations.Cache, Keila.Operations.HealthCache},
        {Keila.Operations.Cache, Keila.Operations.StatusCache},
        {Keila.Operations.Cache, Keila.Operations.MetricsCache},
        # Start Oban
        # Eventletter: in maintenance the queues start paused (ADR 0036)
        %{id: Oban, start: {__MODULE__, :start_oban, []}, type: :supervisor, shutdown: :infinity},
        # Keila Task Supervisor
        {Task.Supervisor, name: Keila.TaskSupervisor},
        # Eventletter: fetches from outside addresses (ADR 0038)
        Keila.SafeFetch,
        Keila.Polls.CalendarLimit,
        # Keila Hashid Config cache
        %{
          id: Keila.Id.Cache,
          start: {Agent, :start_link, [&Keila.Id.hashid_config/0, [name: Keila.Id.Cache]]}
        }
      ] ++ scheduler_spec() ++ tz_updates_spec()

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Keila.Supervisor]

    Supervisor.start_link(children, opts)
    |> tap(fn _ ->
      maybe_fetch_updates()
    end)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  def config_change(changed, _new, removed) do
    KeilaWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  @doc false
  def start_oban() do
    config = oban_config()

    config
    |> Keyword.update(:queues, false, fn
      queues when is_list(queues) -> Keila.Operations.Maintenance.queues(queues)
      other -> other
    end)
    |> Oban.start_link()
  end

  # Eventletter: the times of the cron jobs can be shifted (CRON_OFFSET_MINUTES)
  defp oban_config() do
    offset = Keila.CronOffset.parse!(Application.get_env(:keila, :cron_offset_minutes))
    Keila.CronOffset.apply_to(Application.get_env(:keila, Oban), offset)
  end

  defp maybe_run_migrations() do
    unless Application.get_env(:keila, :skip_migrations) do
      Keila.ReleaseTasks.init()
    end
  end

  defp scheduler_spec() do
    if @env == :test do
      []
    else
      [{Keila.Mailings.Scheduler, []}]
    end
  end

  defp tz_updates_spec() do
    if @env == :test || @env == :dev || Application.get_env(:keila, :disable_tz_updates) do
      []
    else
      [{Tz.UpdatePeriodically, [interval_in_days: 7]}]
    end
  end

  defp maybe_fetch_updates() do
    unless @env == :test do
      :ok = Application.ensure_started(:oban)

      Keila.Instance.UpdateCronWorker.new(%{})
      |> Oban.insert()
    end
  end
end
