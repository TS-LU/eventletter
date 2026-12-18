defmodule KeilaWeb.PublicFormLayoutView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  def build_styles(styles) do
    styles
    |> Enum.filter(fn {_, value} -> Keila.Contacts.Form.Settings.color?(value) end)
    |> Enum.map(fn {key, value} -> ~s{#{key}:#{value}!important} end)
    |> Enum.join(";")
  end
end
