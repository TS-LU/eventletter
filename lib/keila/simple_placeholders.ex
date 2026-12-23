defmodule Keila.SimplePlaceholders do
  @moduledoc """
  Placeholders that people can read, such as `%Vorname%`, in the subject and
  text of a campaign.

  They are stored as written and turned into Liquid right before rendering, so
  the renderers know nothing about them. Every spelling works in every
  language of the interface, in upper or lower case. Liquid that is written by
  hand stays as it is.

  A placeholder without a value disappears together with the space before it:
  `Hello %First name%,` becomes `Hello,`. At the start of a line, the comma
  after it goes as well: `%First name%, are you coming?` becomes
  `are you coming?`. The same applies after the marks of a heading, list item
  or quote in Markdown, and at the start of an emphasis.
  """

  alias Keila.Contacts
  alias Keila.Contacts.Contact
  alias Keila.Mailings.Renderer.Input

  @type key :: :first_name | :name | :email

  # What the buttons insert, by language of the interface
  @spellings [
    first_name: %{"en" => "First name", "de" => "Vorname", "fr" => "Prénom", "lb" => "Virnumm"},
    name: %{"en" => "Name", "de" => "Name", "fr" => "Nom complet", "lb" => "Numm"},
    email: %{"en" => "Email", "de" => "E-Mail", "fr" => "E-mail", "lb" => "E-Mail"}
  ]
  @keys Keyword.keys(@spellings)

  @space " |\\x{00A0}|&nbsp;"
  @token "%(first(?:#{@space})name|vorname|prénom|prenom|virnumm|name|numm|nom(?:#{@space})complet|nom|e-?mail)%"

  # Liquid is matched first and left alone. Without an end it reaches to the end
  # of the text: such an email is invalid, and searching again and again is slow.
  @liquid "\\{%-?\\s*raw\\s*-?%\\}.*?(?:\\{%-?\\s*endraw\\s*-?%\\}|\\z)|\\{\\{.*?(?:\\}\\}|\\z)|\\{%.*?(?:%\\}|\\z)"

  # Stands for placeholders without a value while the text around them is
  # tidied up. Unicode reserves this character for internal use.
  @gap "\uFDD0"
  @gaps "#{@gap}(?:(?:#{@space})*#{@gap})*"

  # What goes together with a gap at the start of a line or emphasis
  @after_gap "(?:,(?:#{@space})?|#{@space})?"

  @doc "The placeholders in the order of the buttons."
  @spec keys() :: [key()]
  def keys(), do: @keys

  @doc "The placeholder in the language of the interface, English for others."
  @spec text(key(), String.t()) :: String.t()
  def text(key, locale) do
    spellings = Keyword.fetch!(@spellings, key)
    "%" <> Map.get(spellings, locale, spellings["en"]) <> "%"
  end

  @text_fields [:text_body, :text_content]
  @html_fields [:html_body, :mjml_body, :json_body, :html_content, :mjml_content]

  @doc """
  Turns the placeholders of an email into Liquid and adds the values of its
  contact. An email without any is returned unchanged.
  """
  @spec to_liquid(Input.t()) :: Input.t()
  def to_liquid(%Input{} = input) do
    text_mode = if input.type == :markdown, do: :markdown, else: :text
    values = values(input)

    translated =
      input
      |> translate_field(:subject, :text, values)
      |> translate_fields(@text_fields, text_mode, values)
      |> translate_fields(@html_fields, :html, values)
      |> translate_campaign_subject(values)

    if translated == input,
      do: input,
      else: %{translated | assigns: Map.put(translated.assigns, "placeholders", values)}
  end

  # Layouts show it as the title of the email
  defp translate_campaign_subject(%Input{assigns: %{"campaign" => %{subject: _}}} = input, values) do
    campaign = Map.update!(input.assigns["campaign"], :subject, &translate(&1, :text, values))
    %{input | assigns: Map.put(input.assigns, "campaign", campaign)}
  end

  defp translate_campaign_subject(input, _values), do: input

  @doc "The placeholders in a text that is not rendered, such as the preview text."
  @spec all(String.t()) :: [String.t()]
  def all(text) when is_binary(text), do: words(text)

  @doc """
  Words between percent signs that are no placeholder, such as `%Vornamme%`.
  They would reach the recipients as they are.
  """
  @spec unknown(String.t()) :: [String.t()]
  def unknown(text) when is_binary(text),
    do: text |> words() |> Enum.reject(&Regex.match?(~r/^#{@token}$/iu, &1))

  # Liquid and addresses ("%C3%BCber%20uns") are skipped, and so is "50%"
  defp words(text) do
    ~r/#{@liquid}|(?:https?:\/\/|mailto:)[^\s"'<>)\]]+|(?<![\p{L}\d%])%(?![0-9A-F]{2})\p{L}[\p{L} \-]{0,28}\p{L}%/su
    |> Regex.scan(text)
    |> List.flatten()
    |> Enum.filter(&String.starts_with?(&1, "%"))
  end

  defp translate_fields(input, fields, mode, values),
    do: Enum.reduce(fields, input, &translate_field(&2, &1, mode, values))

  defp translate_field(input, field, mode, values),
    do: Map.update!(input, field, &translate(&1, mode, values))

  defp translate(map, mode, values) when is_map(map) and not is_struct(map),
    do: Map.new(map, fn {key, value} -> {key, translate(value, mode, values)} end)

  defp translate(list, mode, values) when is_list(list),
    do: Enum.map(list, &translate(&1, mode, values))

  defp translate(text, mode, values) when is_binary(text) do
    if String.contains?(text, "%") do
      ~r/#{@liquid}|#{@token}/isu
      |> Regex.replace(text, &replacement(&1, &2, mode, values))
      |> close_gaps(mode)
    else
      text
    end
  end

  defp translate(other, _mode, _values), do: other

  # Liquid written by hand
  defp replacement(liquid, "", _mode, _values), do: liquid

  defp replacement(_match, word, mode, values) do
    key = key(word)
    if values[key], do: "{{ placeholders.#{key}#{filter(mode)} }}", else: @gap
  end

  defp filter(:html), do: " | escape"
  # Markdown keeps HTML, so a name must not bring any
  defp filter(:markdown), do: ~s( | remove: "<")
  defp filter(:text), do: ""

  # The groups are what stays; everything else that matches is left out
  defp close_gaps(text, mode) do
    if String.contains?(text, @gap),
      do: Regex.replace(gap_pattern(mode), text, "\\1\\2\\3\\4\\5\\6"),
      else: text
  end

  defp gap_pattern(:text) do
    ~r/(#{@liquid})|((?:\A|\n)[ \t]*+)#{@gaps}#{@after_gap}|(?:#{@space})?#{@gaps}/isu
  end

  # An emphasis with nothing but gaps goes completely, as Markdown would show
  # its asterisks. One that goes on after the gap keeps its opening marks.
  defp gap_pattern(:markdown) do
    marks = "(?:\#{1,6}|[-*+]|\\d{1,9}[.)])[ \\t]++|>[ \\t]*+"
    start = "(?:\\A|\\n)[ \\t]*+(?:#{marks})*+"

    empty =
      Enum.map_join(~w(*** ___ ** __ * _), "|", fn mark ->
        Regex.escape(mark) <> @gaps <> Regex.escape(mark)
      end)

    gaps = "(?:#{empty}|#{@gaps})(?:(?:#{@space})(?:#{empty}|#{@gaps}))*"
    open = "(?:\\*{1,3}|_{1,3})"
    before_open = "(?:#{@space}|(?<![\\p{L}\\p{N}*_.,:;!?]))"

    ~r/(#{@liquid})|(#{start})#{gaps}#{@after_gap}|(#{start}#{open})#{@gaps}#{@after_gap}|(?:#{@space})?#{gaps}|(#{before_open}#{open})#{@gaps}#{@after_gap}/isu
  end

  # Tags stay, also when nothing is left in them
  defp gap_pattern(:html) do
    start = "(?:\\A|<(?:p|div|li|td|br|h[1-6]|mj-text)(?:\\s[^<>]*)?\\/?>)\\s*+"
    tag = "(?:strong|b|em|i|u|span)"
    open = "<#{tag}(?:\\s[^<>]*)?>"
    close = "<\\/#{tag}>"

    ~r/(#{@liquid})|(#{start}(?:#{open}){0,5})#{@gaps}((?:#{close})*)#{@after_gap}|(?:#{@space})?((?:#{open}){0,5})#{@gaps}((?:#{close})+)|((?:#{@space})?(?:#{open}){1,5})#{@gaps}#{@after_gap}|(?:#{@space})?#{@gaps}/isu
  end

  defp key(word) do
    case String.downcase(word) do
      "n" <> _ -> "name"
      "e" <> _ -> "email"
      _first_name -> "first_name"
    end
  end

  defp values(%Input{contact: %Contact{} = contact}) do
    %{
      "first_name" => presence(contact.first_name),
      "name" => Contacts.display_name(contact),
      "email" => contact.email
    }
  end

  defp values(%Input{recipient_email: email, recipient_name: name}),
    do: %{"first_name" => nil, "name" => presence(name), "email" => email}

  defp presence(value) when value in [nil, ""], do: nil
  defp presence(value), do: value
end
