defmodule Keila.SystemMailTest do
  # The theme is application config, so these tests do not run in parallel.
  use ExUnit.Case, async: false

  alias Keila.Auth.Emails
  alias Keila.SystemMail

  @url "https://eventletter.example/auth/reset/abc-DEF_123?next=a&b=c"
  @user %{email: "anna@example.com"}

  @kinds [
    {:activate, %{user: @user, url: @url}},
    {:update_email, %{user: @user, url: @url, email: "anna@example.com"}},
    {:password_reset_link, %{user: @user, url: @url}},
    {:login_link, %{user: @user, url: @url}},
    {:verify_sender_from_email, %{email: "anna@example.com", url: @url}}
  ]

  setup do
    previous = Application.get_env(:keila, Keila.Themes, [])
    on_exit(fn -> Application.put_env(:keila, Keila.Themes, previous) end)
    :ok
  end

  defp build(kind, params, locale \\ "en") do
    Gettext.with_locale(KeilaWeb.Gettext.Backend, locale, fn -> Emails.build(kind, params) end)
  end

  describe "the five system emails" do
    for {kind, params} <- @kinds, locale <- ["en", "de", "fr", "lb"] do
      test "#{kind} in #{locale} has text and HTML with the same link" do
        email = build(unquote(kind), unquote(Macro.escape(params)), unquote(locale))

        assert email.html_body =~ "<html lang=\"#{unquote(locale)}\""
        # The link stays intact in the text part and in both places of the HTML part
        assert email.text_body =~ "\n" <> @url <> "\n"
        assert email.html_body =~ ~s(href="#{html(@url)}")
        assert length(String.split(email.html_body, html(@url))) == 4

        # Name and spelling: never the old product name
        refute email.subject =~ "Keila"
        refute email.text_body =~ "Keila"
        refute email.html_body =~ "Keila"
        assert email.html_body =~ "EventLetter"
        assert email.text_body =~ "EventLetter"

        # No tracking and no images
        refute email.html_body =~ "<img"
        refute email.html_body =~ "<script"
        refute Regex.match?(~r/url\(/i, email.html_body)
      end
    end

    test "the password reset email in English" do
      email = build(:password_reset_link, %{user: @user, url: @url})

      assert email.subject == "Reset your password"
      assert [{"", "anna@example.com"}] == email.to
      assert email.text_body =~ "Choose a new password for your account."
      assert email.text_body =~ "If you didn’t request a password reset, ignore this email."
      assert email.html_body =~ ~s(<h1)
      assert email.html_body =~ "Choose new password</a>"
      assert email.html_body =~ "If the button doesn’t work, copy this link into your browser:"
      assert email.html_body =~ "Sent by EventLetter. This link can be used once."
      # The preview text is hidden in the body
      assert email.html_body =~ ~r/display:none[^>]*>Choose a new password for your account\./
    end

    test "the sender verification keeps its warning" do
      email = build(:verify_sender_from_email, %{email: "x@example.com", url: @url})

      assert email.text_body =~ "don’t click the link"
      assert email.html_body =~ "don’t click the link"
    end

    test "Luxembourgish is complete: no English text is left" do
      for {kind, params} <- @kinds do
        en = build(kind, params, "en")
        lb = build(kind, params, "lb")

        refute lb.subject == en.subject
        refute lb.html_body =~ "Sent by"
        refute lb.html_body =~ "If the button doesn’t work"
        refute lb.html_body =~ en.subject

        assert lb.html_body =~
                 "Geschéckt vu EventLetter. Dëse Link kann nëmmen eemol benotzt ginn."

        assert lb.html_body =~
                 "Wann de Knäppchen net funktionéiert, kopéiert dëse Link an Äre Browser:"

        # The preview text and the note are translated, too
        [_, preheader] = Regex.run(~r/display:none[^>]*>(.*?)(?:&zwnj;|<\/div>)/s, lb.html_body)
        refute preheader == ""
        refute preheader =~ ~r/\b(your|the|this)\b/i
      end
    end

    test "the Luxembourgish password reset email" do
      email = build(:password_reset_link, %{user: @user, url: @url}, "lb")

      assert email.subject == "Setzt Äert Passwuert zeréck"
      assert email.text_body =~ "Leet en neit Passwuert fir Äre Kont fest."
      assert email.text_body =~ "Neit Passwuert festleeën:\n" <> @url <> "\n"

      assert email.text_body =~
               "Wann Dir keen neit Passwuert ugefrot hutt, ignoréiert dës E-Mail."

      assert email.html_body =~ "Neit Passwuert festleeën</a>"
    end

    test "German uses du, French uses vous" do
      de = build(:password_reset_link, %{user: @user, url: @url}, "de")
      assert de.subject == "Setze dein Passwort zurück"
      assert de.text_body =~ "Falls du kein neues Passwort angefordert hast"

      fr = build(:login_link, %{user: @user, url: @url}, "fr")
      assert fr.subject == "Votre lien de connexion"
      assert fr.text_body =~ "Si vous n’avez pas demandé"
    end

    test "the sender name is the name of the instance" do
      Application.put_env(:keila, Keila.Themes, name: "Sportverein Beispiel")

      email = build(:password_reset_link, %{user: @user, url: @url})

      assert email.text_body =~ "Sportverein Beispiel"
      assert email.html_body =~ "Sportverein Beispiel"
      assert SystemMail.name() == "Sportverein Beispiel"
    end
  end

  describe "layout" do
    @content %{
      heading: "A <b>heading</b>",
      paragraphs: ["One & two", "\"Three\""],
      action: {"Go <now>", "https://example.com/x?a=1&b=2"},
      note: "Ignore <this>",
      preheader: "Preview & more"
    }

    defp render(content \\ @content), do: SystemMail.put_bodies(Swoosh.Email.new(), content)

    test "escapes every text and the link" do
      email = render()

      refute email.html_body =~ "<b>heading</b>"
      refute email.html_body =~ "Go <now>"
      refute email.html_body =~ "Ignore <this>"
      assert email.html_body =~ "A &lt;b&gt;heading&lt;/b&gt;"
      assert email.html_body =~ "One &amp; two"
      assert email.html_body =~ "https://example.com/x?a=1&amp;b=2"
      assert email.html_body =~ "Preview &amp; more"

      # The text part is not escaped
      assert email.text_body =~ "A <b>heading</b>"
      assert email.text_body =~ "Go <now>:\nhttps://example.com/x?a=1&b=2"
    end

    test "has no button for an address that is not a link" do
      email = render(%{@content | action: {"Go", "javascript:alert(1)"}})

      refute email.html_body =~ "javascript:"
      refute email.html_body =~ "<a "
    end

    test "without a link or preheader the layout still renders" do
      email = render(%{heading: "H", paragraphs: ["P"], one_time: false})

      assert email.html_body =~ "Sent by EventLetter."
      refute email.html_body =~ "This link can be used once."
      refute email.html_body =~ "display:none"
      assert email.text_body =~ "-- \nSent by EventLetter.\n"
    end

    test "uses the colours of the instance when they can be read" do
      Application.put_env(:keila, Keila.Themes,
        accent_color: "#2563eb",
        accent_dark_color: "#1d4ed8",
        accent_text_color: "#ffffff"
      )

      email = render()
      assert email.html_body =~ "background-color:#1d4ed8"
      assert email.html_body =~ ~s(bgcolor="#2563eb")
    end

    test "replaces colours with too little contrast" do
      Application.put_env(:keila, Keila.Themes,
        accent_color: "#fde047",
        accent_dark_color: "#fde047",
        accent_text_color: "#ffffff"
      )

      email = render()
      # The accent line may stay, the button falls back to the neutral colours
      assert email.html_body =~ ~s(bgcolor="#fde047")
      assert email.html_body =~ "background-color:#047857"
      refute email.html_body =~ "border-left:20px solid #fde047"
    end

    test "the link in the dark appearance is readable on the dark card" do
      alias Keila.Themes.Color

      for accent <- [nil, "#1d4ed8", "#7c2d12"] do
        config =
          if accent,
            do: [accent_color: accent, accent_dark_color: accent, accent_text_color: "#ffffff"],
            else: []

        Application.put_env(:keila, Keila.Themes, config)

        [_, color] =
          Regex.run(~r/\.fallback \{ color:(#[0-9a-f]{6}) !important/, render().html_body)

        {:ok, link} = Color.parse(color)
        {:ok, card} = Color.parse("#111827")
        assert Color.contrast(link, card) >= 4.5, "#{color} for #{inspect(accent)}"
      end
    end

    test "every pair of text and background in the default colours reaches 4.5:1" do
      alias Keila.Themes.Color

      pairs = [
        {"#111827", "#ffffff"},
        {"#4b5563", "#ffffff"},
        {"#047857", "#ffffff"},
        {"#f9fafb", "#111827"},
        {"#d1d5db", "#111827"},
        {"#6ee7b7", "#111827"}
      ]

      for {text, background} <- pairs do
        {:ok, a} = Color.parse(text)
        {:ok, b} = Color.parse(background)
        assert Color.contrast(a, b) >= 4.5, "#{text} on #{background}"
      end
    end
  end

  defp html(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
