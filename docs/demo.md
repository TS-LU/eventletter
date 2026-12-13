# Demo instance

A demo lets people click through EventLetter before they install it. It is
the same code as every other instance, started with `DEMO_MODE=true`
([ADR 0021](adr/0021-demo-instance.md)), with invented data that is made new
every few hours. This page explains what the demo does and how to run one
yourself, on your computer or on a server.

## What the demo does

- **No email at all.** The buttons that send are locked and show "No emails
  are sent in the demo.": invitations, updates, reminders, test emails,
  resending, and sending and scheduling a campaign. Previews, the send check
  and the statistics stay open. As a second barrier every delivery is dropped
  inside the application, whatever sender is used. The application also has no
  route to the Internet (see below).
- **Locked pages.** These show "Locked in the demo.":
  - the administration, new projects and deleting a project
  - the forms of senders, the API keys, the CSV import
  - exports of lists of people (contacts, participants, poll results, project)
  - the account (password, email address, second factor), the project name, the
    theme, the senders and the files of events and templates cannot be changed
- **No uploads.** The editor, the attachments of emails and templates refuse
  every file.
- **A banner** says that the data is invented and when it is made new next. On
  the sign-in page it shows the demo login, and the form is filled in with it.
- **A normal user.** The demo login is not an administrator. It owns the
  project "Example Club".

Everything else works as in a normal instance: contacts and groups,
campaigns and the visual editor, layouts, dossiers, events with replies and
the attendance list, date polls, the trash, statistics and the project
settings.

## The data

`Keila.Demo.Seed` creates the project "Example Club" with 38 invented
contacts on `example.org`, five groups, two dossiers, two layouts, four
campaigns (a draft, two sent ones with opens and clicks, one scheduled), three
event types and four events with replies, a date poll with answers, and three
entries in the trash. Dates are relative to the day it runs. It creates no
invitations and no emails, only their results.

## Run the demo yourself

You need Docker with the Compose plugin and about 1 GB of memory.

```sh
mkdir eventletter-demo && cd eventletter-demo
# Copy compose.demo.yaml and the folder demo/ from deploy/ of the repository
# into this folder, then:
cp demo/.env.example .env
chmod 600 .env
# Edit .env: URL_HOST, the three secrets and DEMO_LOGIN_PASSWORD.
./demo/reset.sh
```

`reset.sh` starts the database, makes a new database, fills it, empties the
uploads and starts the application and a small proxy. The demo is then at
`http://127.0.0.1:4010` (set `HOST_PORT` to change the port). Sign in with the
demo login from `.env`. On a server, put a reverse proxy with TLS in front of
that port.

### Reset

Run `demo/reset.sh` from cron at the hours the banner announces. For the
default of three hours, in UTC:

```cron
0 */3 * * *  /srv/eventletter-demo/demo/reset.sh >> /srv/eventletter-demo/reset.log 2>&1
```

Keep `DEMO_RESET_HOURS` in `.env` equal to the interval in cron: the setting
only changes the time the banner shows. A reset takes about half a minute and
the demo is not reachable meanwhile. The data is made new every time and not
copied from a prepared database, so the dates are always around the day of the
reset.

### Separation

- Use an own folder, an own compose project (`eventletter-demo`), own volumes
  and an own `.env`. Do not point the demo at the database, the volumes or the
  secrets of a real instance, and keep it out of the backup jobs of a real
  instance.
- The application sits in a Docker network marked `internal`. Only the proxy is
  also in a normal network, to publish the port. Check it after the first
  start; both commands must print "blocked":

  ```sh
  docker compose -f compose.demo.yaml exec -T app sh -c \
    'wget -T 4 -qO- https://example.org >/dev/null 2>&1 && echo OPEN || echo blocked'
  docker compose -f compose.demo.yaml exec -T app sh -c \
    'wget -T 4 -qO- http://1.1.1.1 >/dev/null 2>&1 && echo OPEN || echo blocked'
  ```

- The log of the application shows the line "Tz failed to read the latest
  version of the IANA time zone data". That is expected without Internet; the
  time zone data in the image is used.
- Limits in `compose.demo.yaml`: 1 CPU and 768 MB for the application, 256 MB
  for the database, limits for processes, and logs of at most 30 MB per
  container. The proxy in front allows requests of 1 MB at most and ten
  requests per second and address. Bot protection and a stricter rate limit
  belong to the reverse proxy or CDN in front.

### The wrong-password brake

The demo has one login that everybody knows. The brake for wrong passwords
(five wrong tries lock an account for 15 minutes) does not lock this login:
otherwise one visitor could keep all others out. Its password is shown on the
sign-in page, so there is nothing to guess. All other accounts are braked as
usual, and the proxy limits the number of requests.

## Privacy

A demo processes the address of the visitor in the logs of the proxies, a
technical session cookie, and the data a visitor types in, until the next
reset. Tell visitors on the page that links to the demo not to enter real
data. The link to the source code in the footer stays, as the license
requires.
