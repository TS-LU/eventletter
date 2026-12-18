defmodule Keila.Setup do
  @moduledoc """
  Sets up the first project of an instance from the command line, without open
  registration and without sending email.

  It reads one JSON object with `email` and `project_name`. The last line of
  its output is JSON with a link that sets the password:

      echo '{"email":"owner@example.org","project_name":"Sample Club"}' \\
        | docker compose exec -T eventletter /opt/app/bin/keila eval "Keila.Setup.run()"

  The application must have started once, so that the database exists. Running
  it again with the same input changes nothing and prints a fresh link. It
  refuses to work once the instance has another project.

  Campaigns are sent through a sender of the project. An optional object
  `sender` creates the first one for an SMTP server, with `from_email`,
  `smtp_relay`, `smtp_port`, `smtp_tls_mode`, `smtp_username`, `smtp_password`
  and, if wanted, `from_name` and `reply_to_email`. A sender that exists already
  keeps its settings.
  """
  use Keila.Repo
  alias Keila.{Accounts, Auth, Mailings, Projects, Roles}
  alias Keila.Projects.Project
  alias KeilaWeb.Router.Helpers, as: Routes

  @smtp_fields ~w[smtp_relay smtp_port smtp_tls_mode smtp_username smtp_password]
  @sender_required ["from_email" | @smtp_fields]
  @sender_fields @sender_required ++ ~w[from_name reply_to_email]

  @type result :: %{
          required(:created) => boolean(),
          required(:user_id) => Auth.User.id(),
          required(:project_id) => Project.id(),
          required(:password_link) => String.t(),
          optional(:sender_id) => Mailings.Sender.id(),
          optional(:sender_created) => boolean()
        }

  @doc "Release entry point. Stops with status 1 when nothing could be set up."
  def run do
    Application.load(:keila)
    input = IO.read(:stdio, :eof)

    {:ok, {status, output}, _} =
      Ecto.Migrator.with_repo(Keila.Repo, fn _ -> answer(input) end)

    IO.puts(output)
    if status != 0, do: System.halt(status)
  end

  @doc false
  @spec answer(String.t() | :eof) :: {0 | 1, String.t()}
  def answer(input) do
    with true <- is_binary(input),
         {:ok, params} <- Jason.decode(input),
         {:ok, result} <- first_project(params) do
      {0, Jason.encode!(Map.put(result, :status, "ok"))}
    else
      {:error, reason} when is_atom(reason) -> failure(reason)
      _ -> failure(:invalid_input)
    end
  end

  defp failure(reason), do: {1, Jason.encode!(%{status: "error", reason: reason})}

  @doc "Creates the project and its responsible member, or finds them again."
  @spec first_project(term()) ::
          {:ok, result()} | {:error, :invalid_input | :already_set_up | :not_initialised}
  def first_project(%{"email" => email, "project_name" => name} = params)
      when is_binary(email) and is_binary(name) do
    email = String.trim(email)
    name = String.trim(name)

    with true <- email != "" and name != "",
         {:ok, sender} <- sender_params(Map.drop(params, ["email", "project_name"])) do
      Repo.transaction(fn ->
        # Two calls at the same time must not both find an empty instance.
        Repo.query!("SELECT pg_advisory_xact_lock(hashtext('eventletter.setup'))")

        case set_up(email, name, sender) do
          {:ok, result} -> result
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    else
      _ -> {:error, :invalid_input}
    end
  end

  def first_project(_), do: {:error, :invalid_input}

  # The input has nothing besides the optional sender.
  defp sender_params(rest) when rest == %{}, do: {:ok, nil}

  defp sender_params(%{"sender" => %{} = sender} = rest) when map_size(rest) == 1 do
    known? = Enum.all?(Map.keys(sender), &(&1 in @sender_fields))
    complete? = Enum.all?(@sender_required, &Map.has_key?(sender, &1))

    if known? and complete? and Enum.all?(sender, &sender_value?/1),
      do: {:ok, sender},
      else: :error
  end

  defp sender_params(_), do: :error

  defp sender_value?({"smtp_port", port}), do: port in 1..65_535
  defp sender_value?({_, value}), do: is_binary(value) and String.trim(value) != ""

  defp set_up(email, name, sender) do
    with true <- Repo.exists?(Auth.Group.root_query()),
         {:ok, user, project, created} <- project(email, name),
         {:ok, sender_result} <- ensure_sender(project, sender) do
      {:ok, Map.merge(result(user, project, created), sender_result)}
    else
      false -> {:error, :not_initialised}
      error -> error
    end
  end

  defp project(email, name) do
    if Repo.exists?(Project) do
      existing(email, name)
    else
      with {:ok, user} <- account(email),
           {:ok, project} <- create_project(user, name) do
        {:ok, user, project, true}
      end
    end
  end

  defp existing(email, name) do
    with %Auth.User{} = user <- Auth.find_user_by_email(email),
         [%Project{name: ^name} = project] <- Repo.all(Project),
         true <- Auth.user_in_group?(user.id, project.group_id),
         :responsible <- Roles.role(project.id, user.id) do
      {:ok, user, project, false}
    else
      _ -> {:error, :already_set_up}
    end
  end

  defp ensure_sender(_project, nil), do: {:ok, %{}}

  # Only the first sender is set up here. It is recognised by its address.
  defp ensure_sender(project, params) do
    address = String.downcase(params["from_email"])

    case Mailings.get_project_senders(project.id) do
      [] ->
        create_sender(project, params)

      senders ->
        case Enum.find(senders, &(&1.from_email == address)) do
          nil -> {:error, :already_set_up}
          sender -> {:ok, %{sender_id: sender.id, sender_created: false}}
        end
    end
  end

  defp create_sender(project, params) do
    from_name = params["from_name"] || project.name

    config =
      params
      |> Map.take(@smtp_fields)
      |> Map.merge(%{"type" => "smtp", "smtp_auth_method" => "password"})

    attrs =
      params
      |> Map.take(["from_email", "reply_to_email"])
      |> Map.merge(%{"name" => from_name, "from_name" => from_name, "config" => config})

    case Mailings.create_sender(project.id, attrs) do
      {:ok, sender} -> {:ok, %{sender_id: sender.id, sender_created: true}}
      {:error, _} -> {:error, :invalid_input}
    end
  end

  # An account that is there already keeps its password. A new one gets a random
  # password that nobody sees, the link sets the real one.
  defp account(email) do
    case Auth.find_user_by_email(email) do
      nil ->
        password = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

        case Auth.create_user(%{email: email, password: password}, skip_activation_email: true) do
          {:ok, user} -> activate(user)
          {:error, _} -> {:error, :invalid_input}
        end

      user ->
        with {:ok, user} <- activate(user), do: ensure_account(user)
    end
  end

  # The first account made by the seeds has no account record yet.
  defp ensure_account(user) do
    if is_nil(Accounts.get_user_account(user.id)) do
      {:ok, account} = Accounts.create_account()
      :ok = Accounts.set_user_account(user.id, account.id)
    end

    {:ok, user}
  end

  defp activate(%Auth.User{activated_at: nil} = user), do: Auth.activate_user(user.id)
  defp activate(user), do: {:ok, user}

  defp create_project(user, name) do
    case Projects.create_project(user.id, %{"name" => name}) do
      {:ok, project} -> {:ok, project}
      {:error, _} -> {:error, :invalid_input}
    end
  end

  defp result(user, project, created) do
    %{
      created: created,
      user_id: user.id,
      project_id: project.id,
      password_link: password_link(user)
    }
  end

  # Valid for one day, like the link of "Forgot password".
  defp password_link(user) do
    {:ok, token} = Auth.create_token(%{scope: "auth.reset", user_id: user.id})
    Routes.auth_url(base_url(), :reset_change_password, token.key)
  end

  # The endpoint is not running here, so the address comes from its settings.
  defp base_url do
    url = Application.get_env(:keila, KeilaWeb.Endpoint, [])[:url] || []
    scheme = url[:scheme] || "http"

    %URI{
      scheme: scheme,
      host: url[:host] || "localhost",
      port: url[:port] || URI.default_port(scheme),
      path: url[:path]
    }
  end
end
