# Installation on a QNAP NAS

EventLetter runs on a QNAP NAS in [Container Station](https://www.qnap.com/en/how-to/tutorial/article/how-to-use-container-station-3) with one file that
you paste in. These steps follow the documentation of the maker and the file was
tested with Docker on a Linux computer. They have **not been tested on a QNAP
device** yet. If something differs on yours, please
[tell us](https://github.com/TS-LU/eventletter/issues).

## Requirements

- A NAS with an **Intel, AMD or 64-bit ARM processor**. The EventLetter image is
  built for `amd64` and `arm64`; versions up to 0.10.0 run on Intel and AMD only.
  It does not run on 32-bit ARM models.
- **Container Station** 3 from the App Center. If the App Center of your model does not offer it, this way does not work.
- At least 2 GB of RAM and 5 GB of free disk space.

## Install

1. Open [compose.nas.yaml](../deploy/compose.nas.yaml) and copy its content into a
   text editor.
2. Replace every value that starts with `CHANGE`:
   - the database password, **in both places**,
   - the IP address of the NAS,
   - a secret key of at least 64 letters and digits (let a password manager
     generate it, and keep a copy),
   - your email address and a first password of at least 10 characters.
3. Open **Container Station → Applications → Create**.
4. Enter the application name `eventletter` and paste your file.
5. Click **Validate**, then **Create**.

The first start downloads the images and takes a few minutes. Then open
`http://<IP address of the NAS>:4000`, sign in with your email address and the
first password, and change the password. After that you can remove the value of
`KEILA_PASSWORD` from the file (`""`); it is only used for an empty database.
If the page does not open, allow port 4000 in the firewall of the NAS.

## Change the address or add a domain

EventLetter accepts its live pages (editors, contact import) only at the address
in `URL_HOST`. Give the NAS a fixed IP address in your router. To open it under
a second address, such as a name in a VPN, list that address in
[`URL_ADDITIONAL_ORIGINS`](configuration.md#further-addresses) (from version 0.8.0).

The file in this guide uses plain HTTP. That is enough for trying out in your
own network: there is no encryption, there are no passkeys, and links in emails
work only there. Before you invite people, set up a domain with a reverse proxy
that has TLS and passes WebSockets (see
[Reverse proxy](installation.md#4-reverse-proxy)), then change these lines:

```yaml
URL_HOST: "events.example.org"
URL_SCHEMA: https
URL_PORT: "443"
```

Behind the reverse proxy also add the line `TRUSTED_PROXIES: "127.0.0.1,::1,<address of the proxy>"`,
with the address of the proxy as EventLetter sees it. Only then are wrong passwords and public
forms also limited per visitor ([`TRUSTED_PROXIES`](configuration.md)).

Do not open port 4000 to the internet.

## Email

Without an SMTP server EventLetter runs, but sends no sign-in or password
emails. Fill in the `MAILER_SMTP_*` lines with the data of your mail provider,
see [Configuration](configuration.md). Invitations and newsletters are sent
through the senders that you add in a project.

## Backups

The database and the uploaded files are in Docker volumes. Do not rely on the
normal folder backup of the NAS to include them. Switch on SSH for the moment,
sign in as an administrator and run, in a folder that your backup covers:

```sh
sudo docker exec eventletter-db-1 pg_dump -U eventletter -Fc eventletter > eventletter.dump
sudo docker exec eventletter-eventletter-1 tar czf - -C /data uploads > uploads.tar.gz
```

The two container names follow from the project name `eventletter`. Keep your
copy of the file with `SECRET_KEY_BASE` in a safe place too. See
[Backup and restore](backup.md).

## Update

Make a backup and read [Upgrading](upgrading.md). Then open the application, choose
**Recreate** from the arrow next to **Edit**, change the version in the `image:`
line and click **Update**.
Your data stay in the volumes. Do not delete the volumes.
