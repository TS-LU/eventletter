# Benutzerhandbuch

[English](../user-guide.md) · **Deutsch** · [Français](../fr/guide-de-l-utilisateur.md)

Die verlinkten Detailseiten sind auf Englisch.

Für Organisatorinnen und Organisatoren, die in EventLetter arbeiten: Kontakte,
Newsletter, Veranstaltungen, Terminumfragen und Exporte. Gäste und Mitglieder
brauchen kein Konto; sie antworten über einen persönlichen Link in ihrer
E-Mail.

Weitere Handbücher: [Installationshandbuch](installationshandbuch.md) ·
[Administrationshandbuch](administrationshandbuch.md)

Sie können alles in der Live-Demo unter <https://demo.eventletter.org>
ausprobieren (nur erfundene Daten, Zurücksetzung alle drei Stunden).

## 1. Anmelden und sich zurechtfinden

- Melden Sie sich mit dem Konto an, das Ihr Administrator angelegt hat.
  Schalten Sie unter Ihrem Konto die Zwei-Faktor-Anmeldung oder einen Passkey
  ein ([Two-factor sign-in](../../two-factor.md)). Mit einem Passkey, den Ihr
  Gerät speichert, melden Sie sich auch ohne E-Mail-Adresse und Passwort an.
  Beim Einschalten der Zwei-Faktor-Anmeldung werden einmalig zehn
  Wiederherstellungscodes angezeigt: **Als PDF herunterladen**, drucken oder im
  Passwortmanager aufbewahren. Die PDF-Datei ist nicht verschlüsselt, bewahren
  Sie sie sicher auf.
- Die **Startseite** eines Projekts zeigt die nächste Veranstaltung mit ihren
  Antworten, die drei üblichen Aufgaben und was zuletzt passiert ist. Am Tag
  einer Veranstaltung steht diese zuoberst, mit **Anwesenheit erfassen**. Die
  Oberfläche folgt der hellen oder dunklen Einstellung Ihres Geräts, bis Sie
  selbst wählen.
- Was Sie tun dürfen, hängt von Ihrer Rolle im Projekt ab: Verantwortlich,
  Redaktion, Helfer oder Lesen ([Roles](../../roles.md)).
- **Suche** im Seitenmenü findet Veranstaltungen, Umfragen und
  E-Mail-Kampagnen nach Titel, Betreff oder Ort.

## 2. Kontakte und Segmente

- Importieren Sie die Mitgliederliste aus einer CSV-Datei. Importieren Sie nach
  Änderungen erneut, statt an zwei Stellen von Hand zu bearbeiten.
- Tragen Sie zusätzliche Informationen wie Vorstandsfunktion oder Sektion in die
  benutzerdefinierten Daten eines Kontakts ein. Segmente können danach filtern.
- Benennen Sie Segmente nach den Personen darin, zum Beispiel «Vorstand», nicht
  nach einer einzelnen Veranstaltung.
- Gelöschte Kontakte und Umfragen bleiben 30 Tage im [Papierkorb](../../trash.md).

## 3. Newsletter

1. Erstellen Sie eine Kampagne, schreiben Sie sie im Editor und wählen Sie ein
   Segment.
2. Verwenden Sie [campaign templates](../../content-templates.md) für Texte, die
   Sie immer wieder versenden.
3. Sprechen Sie die Empfänger mit Namen an: Die Knöpfe **Vorname**,
   **Vor- und Nachname** und **E-Mail-Adresse** unter dem Betreff fügen
   [Platzhalter](../../content-templates.md#placeholders-for-the-contact) wie
   `%Vorname%` ein.
4. **Veranstaltung einfügen** übernimmt eine kommende Veranstaltung als Text
   ([Einzelheiten](../../events.md#event-in-a-newsletter)), **Umfrage
   einfügen** eine Umfrage ([Einzelheiten](../../polls.md#poll-in-a-newsletter)).
   Der Text ändert sich nicht mit, wenn sich Veranstaltung oder Umfrage später
   ändern.
5. Fügen Sie [PDF attachments](../../campaign-attachments.md) hinzu, etwa eine
   Traktandenliste.
6. Senden Sie eine Test-E-Mail an sich selbst. Wählen Sie dann **Senden &
   Planen**: Eine Übersicht zeigt Absender, Empfänger und wer aus der Gruppe
   nicht dabei ist, Betreff, Inhalt, Anhänge und Zeitpunkt und warnt bei
   unbekannten Platzhaltern und bei geänderten Veranstaltungen oder Umfragen.
   Hat sich inzwischen etwas davon geändert, wird nichts versendet, bis Sie die
   markierten Zeilen geprüft und erneut bestätigt haben.
7. Jemanden vergessen? [Senden Sie die Kampagne an weitere Empfänger](../../campaign-resend.md)
   nachträglich; Personen, die sie schon erhalten haben, werden ausgelassen.

[Dossiers](../../dossiers.md) fassen E-Mails, Veranstaltungen und Umfragen
zusammen, die zusammengehören, zum Beispiel alles zu einer Generalversammlung.

## 4. Veranstaltungen

Eine Veranstaltung hat eine Art, ein Datum, einen Ort, einen Antwortmodus und
Einladungen ([Events](../../events.md)).

1. Beginnen Sie mit einer **Veranstaltungsart**, etwa «Monatstreffen». Sie
   enthält Antwortmodus, Fristen, Erinnerungen, Absender und Vorlage für neue
   Veranstaltungen.
2. Wählen Sie den Antwortmodus bewusst: *Opt-out* (Teilnahme erwartet, ausser
   bei Absage) passt zu regelmässigen Treffen, *Opt-in* und *ausdrückliche
   Antwort* passen zu Empfängen und Ausflügen. Ein kurzer Text neben der Wahl
   sagt, wer als Teilnehmer zählt.
3. Nutzen Sie **Vorschau**, Test-E-Mail (Test email) und **Prüfung vor dem
   Versand**, bevor die Einladungen hinausgehen.
4. Versenden Sie die Einladungen. Jede Person erhält einen persönlichen
   Antwortlink und eine Kalenderdatei (`event.ics`). Die Datei einer späteren
   Änderung verschiebt den Eintrag, die Datei einer Absage markiert ihn als
   abgesagt.
5. Verfolgen Sie die Antworten in der Teilnehmerliste. Erinnerungen gehen wie
   eingestellt hinaus.
6. Erfassen Sie bei der Veranstaltung die **Anwesenheit**. **Noch offen**
   zeigt die eingeplanten Personen ohne Eintrag
   ([Attendance](../../events.md#attendance)).

Das Formular einer Veranstaltung ist in Abschnitte mit Sprunglinks gegliedert.
Nach einem fehlgeschlagenen Speichern nennt eine Zeile oben die Abschnitte, die
Sie prüfen müssen.

Ausserdem verfügbar: [open registration](../../events.md#open-registration) mit
Bestätigung per E-Mail, begrenzte Plätze, Gäste und Warteliste, wiederkehrende
Veranstaltungen und eine Nachricht an die Teilnehmenden.

## 5. Terminumfragen, Abstimmungen, Auswahl und Helferlisten

[Polls](../../polls.md) stellen eingeladenen Kontakten eine Frage. Die Art wird
einmal gewählt:

| Art | Verwenden Sie sie, um … |
|---|---|
| Terminumfrage (Date poll) | einen Termin zu finden: Ja, Wenn nötig (abschaltbar) oder Nein für bis zu 20 Termine |
| Abstimmung | Ja, Nein oder Enthaltung einzuholen |
| Auswahl | Personen einen oder mehrere Texte wählen zu lassen |
| Helferliste | sich für Aufgaben oder Schichten mit begrenzter Platzzahl einzutragen |

Einladungen, persönliche Links, Erinnerungen, Abschliessen und Archivieren
funktionieren bei allen vier gleich. Umfragen können anonym sein: Das Ergebnis
erscheint dann erst nach dem Schliessen und ab drei Antworten, und Plätze lassen
sich nicht begrenzen. Ergebnisse lassen sich als CSV exportieren.

Namen und Antworten bleiben nicht für immer gespeichert. Unter
**Projekteinstellungen → Daten** legt das Feld **Monate, bis Namen und Antworten
einer Umfrage gelöscht werden** eine Frist von 1 bis 120 Monaten fest. Neue
Projekte starten mit 12 Monaten; ein Projekt, das es schon vorher gab, hat keine,
bis Sie eine eintragen. Titel, gewählter Termin und Zahlen bleiben
([Einzelheiten](../../polls.md#how-long-answers-are-kept)).

Am Ende der Seite einer Umfrage zeigt der
[Änderungsverlauf](../../polls.md#change-history), was Organisatoren getan
haben, ohne Angaben zu den Antworten.

Bei Terminumfragen:

- Beim Antworten zeigt die Seite, wie viele Termine schon beantwortet sind.
  Offene Termine werden als Nein gespeichert.
- Die Seite der Umfrage nennt den besten Termin und
  [begründet ihn](../../polls.md#why-a-date-is-the-best).
- Für Personen, die nicht in Ihren Kontakten sind, wählen Sie unter **Wer kann
  antworten?** die Option **Alle mit dem Link**. Sie geben einen Link weiter, die
  Personen antworten mit Name oder Kürzel, und die einzelnen Antworten sehen nur
  die Organisatoren. Das Projekt braucht vorher vollständige
  Datenschutzeinstellungen mit einem Link zur Datenschutzerklärung. Die
  Antworten werden 30 Tage nach dem Ende gelöscht, wenn Sie keine andere Zeit
  festlegen ([Open date polls](../../polls.md#open-date-polls)).
- Eingeladene können die Termine mit ihrem eigenen Kalender vergleichen, wenn
  die Instanz das eingeschaltet hat und die Datenschutzangaben des Projekts
  vollständig sind
  ([Einzelheiten](../../polls.md#comparing-with-ones-own-calendar)).

Bei allen vier Arten:

- **Link zum Online-Treffen** steht in den E-Mails und in der Kalenderdatei.
  Veranstaltungen haben dasselbe Feld
  ([Online meeting](../../events.md#online-meeting)).
- **Verantwortliche per E-Mail über neue Antworten informieren** schickt den
  Verantwortlichen des Projekts höchstens einmal pro Stunde eine E-Mail
  ([Einzelheiten](../../polls.md#email-about-new-answers)).

## 6. Exporte und Berichte

[Exports](../../exports.md) liefern Zahlen als CSV und XLSX und das Archiv als
PDF. Personenlisten gibt es nur dort, wo Instanz und Projekt sie erlauben, und
sie werden im Exportprotokoll festgehalten.

## 7. Aussehen und Sprache

Administratoren legen Logo, Farben und Schriften pro Projekt fest
([Theming](../../theming.md)). Die Oberfläche und die Seiten für Mitglieder sind
auf Englisch, Deutsch, Französisch und Luxemburgisch verfügbar; der visuelle
Editor bleibt für Luxemburgisch englisch.

## 8. Bewährte Vorgehensweisen

[Tips](../../tips.md) sammelt Ratschläge zu Kontakten, Veranstaltungen,
Datenschutz und dem Aussehen Ihrer E-Mails. Kurz gesagt: Probieren Sie alles
zuerst auf einer Testinstanz aus, senden Sie sich selbst eine Test-E-Mail,
halten Sie die Mitgliederliste an einer Stelle und notieren Sie, wer was sehen
darf.

## 9. Hilfe

Wenn etwas nicht funktioniert, fragen Sie Ihren Administrator. Er findet Hilfe
auf der Seite [Troubleshooting](../../troubleshooting.md). Newsletter-Editor,
Kontakte und Formulare folgen der [Keila-Dokumentation](https://www.keila.io/docs/).
