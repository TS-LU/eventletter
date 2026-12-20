# Installationshandbuch

[English](../installation-guide.md) · **Deutsch** · [Français](../fr/guide-d-installation.md)

Die verlinkten Detailseiten sind auf Englisch.

Dieses Handbuch führt Sie von einem leeren Linux-Server zu einer laufenden
EventLetter-Instanz. Es fasst die Schritte an einer Stelle zusammen; die
verlinkten Seiten enthalten die Details. Rechnen Sie mit etwa 30 Minuten, wenn
DNS und ein SMTP-Dienst bereitstehen.

Weitere Handbücher: [Administrationshandbuch](administrationshandbuch.md) ·
[Benutzerhandbuch](benutzerhandbuch.md)

## 1. Was Sie brauchen

| Was | Hinweise |
|---|---|
| Ein Linux-Server | Docker Engine und Docker Compose v2, mindestens 1 GB freier Arbeitsspeicher und 5 GB Speicherplatz |
| Eine Domain oder Subdomain | Zum Beispiel `events.example.org`, die auf den Server zeigt |
| Ein Reverse-Proxy mit TLS | nginx, Caddy, Apache, Traefik oder Plesk. Der Container lauscht nur auf `127.0.0.1:4000` |
| Ein SMTP-Dienst | Für System-E-Mails und für den Versand. Idealerweise auf einer eigenen Absender-Subdomain wie `mail.example.org` |

EventLetter läuft mit PostgreSQL aus dem öffentlichen Container-Image
`ghcr.io/ts-lu/eventletter`. Auf dem Server ist keine weitere Software nötig.

## 2. Dateien beschaffen

```sh
mkdir eventletter && cd eventletter
curl -fsSLO https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/compose.yaml
curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/.env.example -o .env
chmod 600 .env
```

## 3. Konfigurieren

Bearbeiten Sie `.env`. Setzen Sie mindestens:

| Variable | Wert |
|---|---|
| `EVENTLETTER_VERSION` | Das neueste [Release](https://github.com/TS-LU/eventletter/releases) |
| `URL_HOST` | Ihre Domain |
| `SECRET_KEY_BASE` | `openssl rand -base64 64 \| tr -d '\n'` |
| `POSTGRES_PASSWORD` | `openssl rand -hex 24` |
| `KEILA_USER` | E-Mail-Adresse des ersten Administrators |
| `KEILA_PASSWORD` | Anfangspasswort, mindestens zehn Zeichen |
| `MAILER_SMTP_*` | Ihr SMTP-Dienst |

Halten Sie `.env` aus der Versionsverwaltung und aus Backups heraus, die andere
lesen können. Alle Variablen sind unter [Configuration](../../configuration.md)
beschrieben.

## 4. Starten

```sh
docker compose up -d
docker compose logs -f eventletter
```

Entfernen Sie nach dem ersten erfolgreichen Start `KEILA_PASSWORD` aus `.env`.

## 5. Reverse-Proxy und TLS

Leiten Sie den HTTPS-Verkehr für Ihre Domain an `http://127.0.0.1:4000` weiter
und reichen Sie WebSockets durch, denn der Editor verwendet Live-Verbindungen.
Senden Sie den Header `Strict-Transport-Security`, sobald alles über HTTPS
funktioniert. Beispiele für nginx und Plesk finden Sie unter
[Installation](../../installation.md#4-reverse-proxy) und
[Installation with Plesk](../../installation-plesk.md).

## 6. Erste Anmeldung

1. Öffnen Sie `https://<Ihre Domain>` und melden Sie sich mit dem
   Administratorkonto an.
2. Lesen Sie die Seite **Wichtige Hinweise vor dem Start**. Sie listet auf, was
   Sie als Betreiber übernehmen
   ([What you remain responsible for](../../operator-duties.md)).
3. Legen Sie ein Projekt an und fügen Sie einen Absender hinzu. Senden Sie eine
   Test-E-Mail an sich selbst, bevor Sie Kontakte importieren.
4. Legen Sie unter **Design** Logo, Farben und Namen fest
   ([Theming](../../theming.md)).
5. Schalten Sie die Zwei-Faktor-Anmeldung für Administratoren ein
   ([Two-factor sign-in](../../two-factor.md)).

Wie Sie eine Instanz für jemand anderen ohne offene Registrierung und ohne
E-Mail einrichten, lesen Sie unter
[Set up a project from the command line](../../installation.md#set-up-a-project-from-the-command-line).

## 7. Ausprobieren ohne echte E-Mails

Verwenden Sie für eine Testinstanz das Mailpit-Add-on: Jede E-Mail landet in
Mailpit, und nichts erreicht echte Personen. Nehmen Sie erfundene Kontakte,
niemals eine Kopie der Mitgliederliste. Siehe
[Test instance without real email](../../installation.md#test-instance-without-real-email).

## 8. Vor der ersten echten E-Mail

- Richten Sie SPF, DKIM und DMARC für die Absenderdomain ein
  ([Sender domain](../../configuration.md#sender-domain)).
- Setzen Sie `DISABLE_REGISTRATION=true`, damit nur der Administrator Konten
  anlegt.
- Richten Sie die Datensicherung ein und testen Sie die Wiederherstellung
  einmal ([Backup and restore](../../backup.md)).
- Lesen Sie die [Tips](../../tips.md).

## 9. Installation prüfen

- `docker compose ps` zeigt die Dienste als laufend an.
- Die Seite öffnet sich über HTTPS und die Anmeldung funktioniert.
- Eine Test-E-Mail kommt an, mit gültiger Signatur im Mailprogramm.
- Unter **Konto und Info**, **Datensicherungen**, wird die letzte Sicherung
  angezeigt, sobald das Sicherungsskript gelaufen ist.

Wenn etwas nicht funktioniert, siehe [Troubleshooting](../../troubleshooting.md).

## Weiter

Fahren Sie mit dem [Administrationshandbuch](administrationshandbuch.md) fort.
