defmodule Keila.Events.OnlineMeetingTest do
  use ExUnit.Case, async: true

  alias Keila.Events.{Emails, Event, Ics, OnlineMeeting, Participant}
  alias Keila.Polls.Poll

  @url "https://meet.example.org/room?pwd=a,b;c&x=1"

  @event %Event{
    id: "evt_test",
    version: 1,
    title: "Board meeting",
    starts_at: ~U[2030-06-01 18:00:00Z],
    time_zone: "Europe/Luxembourg",
    all_day: false,
    state: :published,
    language: "en",
    reply_mode: :opt_in,
    online_meeting_url: @url,
    updated_at: ~U[2030-05-01 08:00:00Z]
  }

  @participant %Participant{id: "evp_test", state: :pending, link_version: 1}

  # Unfolds lines folded after 75 octets (RFC 5545, section 3.1).
  defp ics(event), do: event |> Ics.build() |> String.replace("\r\n ", "")

  defp error(params) do
    changeset = Event.update_changeset(%{@event | online_meeting_url: nil}, params)
    Keyword.get(changeset.errors, :online_meeting_url)
  end

  describe "the link" do
    test "only complete https links are accepted" do
      for url <- [
            "https://example.org",
            "HTTPS://example.org/a",
            "https://zoom.example/j/1?pwd=x#y",
            "https://meet.example.org/Comité"
          ] do
        assert OnlineMeeting.valid?(url), url
      end

      for url <- [
            "http://example.org",
            "javascript:alert(1)",
            "mailto:someone@example.org",
            "example.org/meet",
            "//example.org/meet",
            "https://",
            "https:///path",
            "https://trusted.example@other.invalid/",
            "https://trusted.example\\@other.example/",
            "https://example.org/a b",
            "https://example.org/\r\nBEGIN:VALARM",
            "https://example.org/" <> <<0x202E::utf8>> <> "gpj",
            "https://example.org/\"><script>"
          ] do
        refute OnlineMeeting.valid?(url), url

        assert {"must be a complete link that starts with https://", _} =
                 error(%{"online_meeting_url" => url})
      end
    end

    test "surrounding space is removed and an empty entry clears the field" do
      changeset = Event.update_changeset(@event, %{"online_meeting_url" => "  #{@url}x \n"})
      assert changeset.changes.online_meeting_url == @url <> "x"

      for empty <- ["", "   "] do
        changeset = Event.update_changeset(@event, %{"online_meeting_url" => empty})
        assert changeset.valid?
        assert Ecto.Changeset.get_field(changeset, :online_meeting_url) == nil
      end
    end

    test "the length is limited" do
      url = "https://example.org/" <> String.duplicate("a", 2000)
      assert error(%{"online_meeting_url" => url})
    end

    test "a changed link is a change that participants are told about" do
      changeset = Event.update_changeset(@event, %{"online_meeting_url" => @url <> "2"})
      assert changeset.changes.version == 2
    end

    test "polls check the link the same way" do
      params = %{
        "title" => "Dates",
        "project_id" => "np_1",
        "online_meeting_url" => "http://x.org"
      }

      assert Keyword.has_key?(Poll.creation_changeset(params).errors, :online_meeting_url)

      params = %{params | "online_meeting_url" => "https://x.org"}
      refute Keyword.has_key?(Poll.creation_changeset(params).errors, :online_meeting_url)
    end
  end

  describe "emails" do
    test "the invitation names the link in HTML and in plain text" do
      content = Emails.build(:invitation, @event, @participant)

      assert content.text_body =~ "Online meeting: " <> @url
      assert content.html_body =~ ~s(<a href="https://meet.example.org/room?pwd=a,b;c&amp;x=1")
      assert content.html_slots["infos"] =~ "Online meeting:"
    end

    test "the label follows the language of the event" do
      for {language, label} <- [
            {"de", "Online-Treffen:"},
            {"fr", "Réunion en ligne :"},
            {"lb", "Online-Reunioun:"}
          ] do
        content = Emails.build(:invitation, %{@event | language: language}, @participant)
        assert content.text_body =~ label <> " " <> @url
      end
    end

    test "no link for a cancellation, the waiting list or a removed person" do
      cancelled = Emails.build(:cancellation, %{@event | state: :cancelled}, @participant)
      refute cancelled.html_body =~ "meet.example.org"
      refute cancelled.text_body =~ "meet.example.org"

      for state <- [:waitlisted, :cancelled_by_organiser] do
        content = Emails.build(:confirmation, @event, %{@participant | state: state})
        refute content.html_body =~ "meet.example.org"
        refute content.text_body =~ "meet.example.org"
      end
    end

    test "an event part without a participant never names the link" do
      content = Emails.render("Please confirm", [{:event, @event}])
      refute content.html_body =~ "meet.example.org"
      refute content.text_body =~ "meet.example.org"
    end
  end

  describe "calendar file" do
    test "the link is in the description and stands in for place and URL" do
      file = ics(@event)

      assert file =~ "DESCRIPTION:Online meeting: https://meet.example.org/room?pwd=a\\,b\\;c&x=1"
      assert file =~ "LOCATION:https://meet.example.org/room?pwd=a\\,b\\;c&x=1\r\n"
      assert file =~ "URL:#{@url}\r\n"
    end

    test "a place and a link with more information are kept" do
      file =
        ics(%{@event | location: "Town hall", external_url: "https://example.org/information"})

      assert file =~ "LOCATION:Town hall\r\n"
      assert file =~ "URL:https://example.org/information\r\n"
      assert file =~ "Online meeting: https://meet.example.org/room"
    end

    test "without a link nothing changes" do
      file = ics(%{@event | online_meeting_url: nil})

      refute file =~ "LOCATION"
      refute file =~ "URL:"
      refute file =~ "Online meeting"
    end
  end
end
