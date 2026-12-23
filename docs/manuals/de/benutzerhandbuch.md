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
  ein ([Two-factor sign-in](../../two-factor.md)).
- Die **Startseite** eines Projekts zeigt die nächste Veranstaltung mit ihren
  Antworten, die drei üblichen Aufgaben und was zuletzt passiert ist. Die
  Oberfläche folgt der hellen oder dunklen Einstellung Ihres Geräts, bis Sie
  selbst wählen.
- Was Sie tun dürfen, hängt von Ihrer Rolle im Projekt ab: Verantwortlich,
  Redaktion, Helfer oder Lesen ([Roles](../../roles.md)).

## 2. Kontakte und Segmente

- Importieren Sie die Mitgliederliste aus einer CSV-Datei. Importieren Sie nach
  Änderungen erneut, statt an zwei Stellen von Hand zu bearbeiten.
- Tragen Sie zusätzliche Informationen wie Vorstandsfunktion oder Sektion in die
  benutzerdefinierten Daten eines Kontakts ein. Segmente können danach filtern.
- Benennen Sie Segmente nach den Personen darin, zum Beispiel «Vorstand», nicht
  nach einer einzelnen Veranstaltung.
- Gelöschte Kontakte bleiben 30 Tage im [Papierkorb](../../trash.md).

## 3. Newsletter

1. Erstellen Sie eine Kampagne, schreiben Sie sie im Editor und wählen Sie ein
   Segment.
2. Verwenden Sie [campaign templates](../../content-templates.md) für Texte, die
   Sie immer wieder versenden.
3. Fügen Sie [PDF attachments](../../campaign-attachments.md) hinzu, etwa eine
   Traktandenliste.
4. Prüfen Sie in der Kampagnenliste das Segment und die Zahl der Empfänger,
   senden Sie eine Test-E-Mail an sich selbst und versenden oder planen Sie
   dann.
5. Jemanden vergessen? [Senden Sie die Kampagne an weitere Empfänger](../../campaign-resend.md)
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
   Antwort* passen zu Empfängen und Ausflügen.
3. Nutzen Sie **Vorschau**, Test-E-Mail (Test email) und **Prüfung vor dem
   Versand**, bevor die Einladungen hinausgehen.
4. Versenden Sie die Einladungen. Jede Person erhält einen persönlichen
   Antwortlink.
5. Verfolgen Sie die Antworten in der Teilnehmerliste. Erinnerungen gehen wie
   eingestellt hinaus.
6. Erfassen Sie bei der Veranstaltung die **Anwesenheit**.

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

Bei Terminumfragen:

- Beim Antworten zeigt die Seite, wie viele Termine schon beantwortet sind.
  Offene Termine werden als Nein gespeichert.
- Die Seite der Umfrage nennt den besten Termin und
  [begründet ihn](../../polls.md#why-a-date-is-the-best).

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
([Theming](../../theming.md)). Die Oberfläche ist auf Englisch, Deutsch und
Französisch verfügbar; Seiten für Mitglieder auch auf Luxemburgisch.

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
