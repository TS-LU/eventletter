defmodule KeilaWeb.McpConnectionView do
  use KeilaWeb, :view

  def error_text(:not_allowed),
    do:
      dgettext(
        "eventletter",
        "This assistant is not permitted on this instance. The administrator can permit it."
      )

  def error_text(:unavailable),
    do:
      dgettext(
        "eventletter",
        "The details of the assistant could not be read. Please try again later."
      )

  def error_text(:expired),
    do:
      dgettext(
        "eventletter",
        "This page has expired. Start the connection again in the assistant."
      )

  def error_text(:invalid),
    do: dgettext("eventletter", "The request of the assistant is not valid.")

  @doc """
  A list of connections, each with a button to end it. `path` gets the id and
  returns the address to disconnect; `show` is `:user` or `:project`.
  """
  def connections(assigns) do
    ~H"""
    <div class="grid gap-4">
      <div
        :for={connection <- @connections}
        class="bg-gray-800 p-4 sm:p-8 flex flex-col sm:flex-row sm:items-center gap-4"
      >
        <div class="flex-grow min-w-0 break-words">
          <h3 class="font-light text-2xl">{connection.client_name}</h3>
          <p class="text-sm">
            {if @show == :user, do: connection.user.email, else: connection.project.name}
          </p>
          <p class="text-sm">
            {dgettext("eventletter", "Connected on")}: {local_datetime_tag(connection.inserted_at)}
          </p>
          <p class="text-sm">
            {dgettext("eventletter", "Last used")}: {local_datetime_tag(connection.last_used_at)}
          </p>
        </div>
        <.form for={%{}} action={@path.(connection.id)} method="post">
          <button class="button button--text button--large min-h-[44px]">
            {render_icon(:trash)}
            {dgettext("eventletter", "Disconnect")}
          </button>
        </.form>
      </div>
    </div>
    """
  end
end
