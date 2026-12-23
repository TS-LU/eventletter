# Administrationshandbuch

[English](../administration-guide.md) · **Deutsch** · [Français](../fr/guide-d-administration.md)

Die verlinkten Detailseiten sind auf Englisch.

Für die Person, die eine EventLetter-Instanz betreibt: Konten, Versand,
Updates, Datensicherung, Sicherheit und Überwachung. Richten Sie die Instanz
zuerst mit dem [Installationshandbuch](installationshandbuch.md) ein.

Weitere Handbücher: [Benutzerhandbuch](benutzerhandbuch.md)

## 1. Pflichten und Verantwortung

Sie sind der Betreiber. EventLetter erhebt keinen Anspruch darauf, dass eine
Instanz die DSGVO einhält. Typische Pflichten sind ein Verzeichnis der
Verarbeitungstätigkeiten, Verträge mit Auftragsverarbeitern (Hosting,
E-Mail-Dienst), eine eigene Datenschutzerklärung, die Sicherheit des Servers
und ein Plan für Datenpannen. Lesen Sie
[What you remain responsible for](../../operator-duties.md) und tragen Sie Ihre
Datenschutzerklärung unter **Einstellungen**, **Datenschutz** jedes Projekts ein.

## 2. Konten, Projekte und Rollen

- Administratoren der Instanz legen Konten unter **Nutzer** an und für jede
  Gruppe ein Projekt. Halten Sie Kontakte, die eine Gruppe nicht sehen darf, in
  einem eigenen Projekt.
- Mit `DISABLE_REGISTRATION=true` kann sich niemand selbst registrieren.
- Jedes Projektmitglied hat eine von vier Rollen: Verantwortlich, Redaktion,
  Helfer, Lesen ([Roles](../../roles.md)). Ein Mitglied ohne gewählte Rolle ist
  verantwortlich.
- Schützen Sie Konten mit Zwei-Faktor-Anmeldung oder Passkeys. `TWO_FACTOR` ist
  `optional`, `required` oder `off`
  ([Two-factor sign-in](../../two-factor.md), [Configuration](../../configuration.md#sign-in-and-sessions)).
  Dieselbe Seite zeigt, wie Sie den zweiten Faktor eines Nutzers zurücksetzen.
- Mit einem Passkey kann man sich auch ohne E-Mail-Adresse und Passwort
  anmelden ([Einzelheiten](../../two-factor.md#sign-in-with-a-passkey-alone)).
  Ein neues Passwort entfernt keine Passkeys; nach dem Zurücksetzen des
  Passworts listet die Seite sie auf, jeden mit einem Knopf zum Entfernen.

## 3. Konfiguration

Alles wird mit Umgebungsvariablen in `.env` eingestellt
([Configuration](../../configuration.md)). Führen Sie nach einer Änderung
erneut `docker compose up -d` aus. Die wichtigsten Gruppen:

| Thema | Wo |
|---|---|
| Domain, Registrierung, Update-Prüfung | [Instance](../../configuration.md#instance) |
| System-E-Mails | [System email (SMTP)](../../configuration.md#system-email-smtp) |
| Versandgeschwindigkeit und Verbindungen | [Sending](../../configuration.md#sending) |
| Absenderdomain mit SPF, DKIM, DMARC | [Sender domain](../../configuration.md#sender-domain) |
| Spam-Schutz für Formulare | [Spam protection for forms](../../configuration.md#spam-protection-for-forms) |
| Logo, Farben, Schriften | [Theme](../../configuration.md#theme), [Theming](../../theming.md) |
| Veranstaltungen und Umfragen | [Events and polls](../../configuration.md#events-and-polls) |

## 4. E-Mail-Versand

- Kampagnen gehen über die Absender eines Projekts hinaus, System-E-Mails über
  den `MAILER_SMTP_*`-Server.
- Prüfen Sie jeden Absender mit einer Test-E-Mail, auch auf einem Smartphone.
- Grosse Kampagnen werden absichtlich langsam versendet: `SMTP_MAX_CONNECTIONS`
  begrenzt die offenen Verbindungen (Standard 3, erlaubt 1 bis 5). Erhöhen Sie
  den Wert nur, wenn Ihr Mailserver es erlaubt.
- Zustellprobleme und Bounces: [Email delivery](../../events.md#email-delivery)
  und [Troubleshooting](../../troubleshooting.md#emails).

## 5. Updates

1. Lesen Sie das [Changelog](../../../CHANGELOG.md) und die Hinweise jeder
   Version zwischen Ihrer und der neuen ([Upgrading](../../upgrading.md)).
2. Erstellen Sie eine Datensicherung und prüfen Sie, ob sie vollständig ist.
3. Setzen Sie `EVENTLETTER_VERSION` in `.env` und führen Sie dann aus:

   ```sh
   docker compose pull
   docker compose up -d
   docker compose logs -f eventletter
   ```

Migrationen laufen beim Start. Administratoren sehen einen Hinweis, wenn eine
neuere Version erschienen ist (die tägliche Prüfung schalten Sie mit
`DISABLE_UPDATE_CHECK=true` aus).

**Zurückrollen:** Spielen Sie die vor dem Update erstellte Datensicherung ein
und setzen Sie die alte Version. Es genügt nicht, nur die Image-Version
zurückzusetzen ([Rolling back](../../upgrading.md#rolling-back)).

## 6. Datensicherung und Wiederherstellung

Sichern Sie die Datenbank, das Uploads-Volume und separat die Datei `.env` mit
`SECRET_KEY_BASE`. Das Skript `ops/backup.sh` erledigt das, behält
`BACKUP_KEEP_DAYS` Tage und schreibt eine Statusdatei, die die Seite
**Datensicherungen** anzeigt (**Konto und Info**). Starten Sie es per Cron,
kopieren Sie die Sicherungen vom Server weg, bewahren Sie sie verschlüsselt auf
und testen Sie die Wiederherstellung mindestens einmal
([Backup and restore](../../backup.md)). Übernehmen Sie nach einem Update das
Skript der neuen Version.

Administratoren können die neueste Sicherung auch auf der Seite
**Datensicherungen** herunterladen, verschlüsselt mit Ihrem öffentlichen
Schlüssel. Das ist aus, bis Sie es einrichten
([Download in the browser](../../backup.md#download-in-the-browser)). Die Seite
fragt das Passwort erneut ab, erlaubt drei Downloads pro Stunde, informiert
jeden Administrator per E-Mail und führt 12 Monate lang ein Protokoll.

Eine Wiederherstellung bringt Antworten offener Terminumfragen zurück, die
inzwischen gelöscht waren. Wiederholen Sie diese Löschungen, bevor Sie die
Anwendung starten
([Open date polls after a restore](../../backup.md#open-date-polls-after-a-restore)).

## 7. Sicherheit

- Liefern Sie nur über HTTPS aus und halten Sie den Server aktuell.
- Tragen Sie Ihren Reverse-Proxy in `TRUSTED_PROXIES` ein
  ([Configuration](../../configuration.md#sign-in-and-sessions)). Ohne diesen
  Eintrag zählt die Bremse für falsche Passwörter nur je E-Mail-Adresse. Mit
  ihm zählen die Grenzen auch je IP-Adresse, eine IPv6-Adresse mit ihrem ganzen
  /64-Netz.
- Halten Sie `SECRET_KEY_BASE` geheim. Stellen Sie mit demselben Wert wieder
  her, sonst müssen Nutzer mit Zwei-Faktor-Anmeldung einen Wiederherstellungscode
  verwenden.
- Schlüssel der Instanz (Überwachung, Betrieb) sind von Projektschlüsseln
  getrennt ([Instance keys](../../admin-api.md)). Geben Sie jedem Schlüssel nur
  die nötigsten Rechte.
- Personenlisten verlassen das System nur dort, wo Instanz und Projekt es
  erlauben ([Exports](../../exports.md)).
- Klicks zählen und die Schlüssel der Instanz:
  [What you remain responsible for](../../operator-duties.md#counting-clicks-in-newsletters).
- Der Vergleich einer Terminumfrage mit dem eigenen Kalender ist aus, bis Sie
  `POLLS_CALENDAR_CHECK=true` setzen; der Server ruft dann Adressen ab, die
  Personen eintippen. Erledigen Sie vorher, was unter
  [Comparing with a calendar](../../operator-duties.md#comparing-with-a-calendar)
  steht.

## 8. Überwachung und Betrieb

Mit `ADMIN_API_ENABLED=true` bietet die Schnittstelle für Instanzschlüssel
Status, Überwachung, das Stoppen des gesamten Versands und einen
Wartungsmodus ([Instance keys](../../admin-api.md)). Lassen Sie Cron oder Ihre
Überwachung jeden Exit-Code des Sicherungsskripts melden, der nicht 0 ist. Das
Log ist die erste Anlaufstelle: `docker compose logs --tail 200 eventletter`.

## 9. Papierkorb und Daten

Gelöschte Kontakte, Kampagnen, Umfragen und Entwürfe bleiben 30 Tage im
[Papierkorb](../../trash.md). `MESSAGE_RETENTION_DAYS` (Standard 30) legt fest,
nach wie vielen Tagen der Text versendeter und fehlgeschlagener Nachrichten
gelöscht wird; Zähler und Statistiken bleiben erhalten.
Namen und Antworten von Umfragen werden nach der Frist gelöscht, die jedes
Projekt unter **Projekteinstellungen → Daten** festlegt
([Aufbewahrung der Antworten](../../polls.md#how-long-answers-are-kept)). Neue
Projekte starten mit 12 Monaten. **Projekte, die es schon vor dieser Einstellung
gab, haben keine Frist:** Bitten Sie die Verantwortlichen, eine einzutragen.
Wenn eine Person Auskunft über ihre Daten verlangt, siehe [Exports](../../exports.md).

## 10. Fehlerbehebung

[Troubleshooting](../../troubleshooting.md) listet Symptome und Lösungen auf:
Container startet nicht, Seite nicht erreichbar, E-Mails, Veranstaltungen,
Design, Links, die nicht mehr funktionieren, nach einem Upgrade.
