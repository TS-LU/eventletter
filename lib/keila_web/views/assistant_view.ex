defmodule KeilaWeb.AssistantView do
  @moduledoc """
  Parts that the assistants share (ADR 0022).
  """
  use KeilaWeb, :view

  @doc """
  The progress bar of an assistant. `steps` is a list of
  `{key, label, path}`; a path of `nil` is a step that is not open yet.
  """
  def progress(assigns) do
    ~H"""
    <nav aria-label={dgettext("eventletter", "Progress")} class="mb-6">
      <ol class="flex gap-1 sm:gap-2" data-assistant-progress>
        <li :for={{{key, label, path}, number} <- Enum.with_index(@steps, 1)} class="flex-1 min-w-0">
          <a
            :if={path}
            href={path}
            aria-current={key == @current && "step"}
            class={[
              "min-h-[2.75rem] flex flex-col justify-center border-t-4 pt-1 text-sm",
              color(key, @current)
            ]}
          >
            <span>{number}</span>
            <span class="truncate">{label}</span>
          </a>
          <span
            :if={!path}
            class={[
              "min-h-[2.75rem] flex flex-col justify-center border-t-4 pt-1 text-sm",
              color(key, @current)
            ]}
          >
            <span>{number}</span>
            <span class="truncate">{label}</span>
          </span>
        </li>
      </ol>
    </nav>
    """
  end

  defp color(current, current), do: "border-emerald-500 text-gray-100 font-bold"
  defp color(_key, _current), do: "border-gray-700 text-gray-300"
end
