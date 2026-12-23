defmodule KeilaWeb.OpenPollNotice do
  @moduledoc """
  The privacy notice of open date polls.

  The texts are in a module that implements this behaviour and is set with
  `config :keila, KeilaWeb.OpenPollNotice, texts: Module`. Without it the public
  page takes no answers: nobody may answer without having read the notice.

  Every function gets the poll, its settings (`Keila.Polls.OpenSettings`) and
  the settings of the project. It returns texts in the current Gettext locale.
  """
  alias Keila.Polls.{OpenSettings, Poll}
  alias Keila.ProjectSettings.Settings

  @doc "Paragraphs above the button, including the one about counts when they are shown."
  @callback first_level(Poll.t(), OpenSettings.t(), Settings.t()) :: [String.t()]

  @doc "The right to object, shown in a box of its own."
  @callback objection(Poll.t(), OpenSettings.t(), Settings.t()) :: String.t()

  @doc "The page with all details: headings with their paragraphs."
  @callback second_level(Poll.t(), OpenSettings.t(), Settings.t()) :: [
              {String.t(), [String.t()]}
            ]

  @doc "The module with the texts, or `nil`."
  @spec texts() :: module() | nil
  def texts, do: Application.get_env(:keila, __MODULE__, [])[:texts]
end
