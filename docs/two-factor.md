# Two-factor sign-in

With two-factor sign-in, a password alone is not enough to get into an
account. After the password, EventLetter asks for a six-digit code from an
authenticator app on your phone. Design: [ADR 0013](adr/0013-two-factor-sign-in.md).

It is optional for every user. Nothing changes for users who do not turn it
on.

## What you need

An authenticator app that supports time-based codes (TOTP), for example
Aegis or 2FAS (Android), Google Authenticator, Microsoft Authenticator, or a
password manager such as Bitwarden or 1Password. The app works without a
network connection.

## Turn it on

1. Open **Account** in the menu and choose **Manage two-factor sign-in**.
2. Enter your current password and choose **Set up two-factor sign-in**.
3. Add a new entry in your app: scan the QR code, or type in the key shown
   below it.
4. Enter the six-digit code that the app shows and choose **Turn on**.
5. EventLetter shows ten recovery codes. Download them as a PDF, print them or
   keep them in your password manager. They are shown only once.

The PDF file is made as part of the page that shows the codes: EventLetter
keeps no copy and no link from which the file could be fetched again. The file
itself is not encrypted. Keep it in a safe place.

Finish the setup within 15 minutes and in the same browser window. If it
takes longer, or if you start a new setup somewhere else, start again with
the password. Another signed-in session of your account cannot see the key
or finish your setup.

You get an email confirming that two-factor sign-in is on.

## Sign in

Enter your email address and password as before. On the next page, enter the
code that your app shows. The page is valid for five minutes; after that you
start again with the password.

A code works once. If it was just used, wait for the next one.

## Passkeys

A passkey confirms the sign-in with your fingerprint, face or the PIN of your
device. After the password it can be used instead of a code, and on the
sign-in page it can replace email address and password. Passkeys are an
addition: they need a turned-on second factor, and password, codes and
recovery codes keep working. Design: [ADR 0014](adr/0014-passkeys.md) and
[ADR 0039](adr/0039-sign-in-with-a-passkey-alone.md).

Add one on the two-factor page under **Passkeys**: give it a name (for
example "Phone"), enter your current password and a current code (or a
recovery code), and choose **Add a passkey**.
Your browser or device asks you to confirm. You can add up to ten passkeys,
for example one per device. Passkeys that your device synchronises (for
example through the password manager of the platform) work on your other
devices too. It is a good idea to have two, and to keep the recovery codes.

### Sign in with a passkey alone

Choose **Sign in with a passkey** on the sign-in page, pick your passkey and
confirm with your PIN, fingerprint or face. No code is asked for. "Stay signed
in on this device" applies as with the password.

This works for passkeys that your device or password manager stores and that
checked you while you added them; the list under **Passkeys** says which ones
do. A passkey added with an earlier version, and some security keys, work only
as a second step. To sign in without a password, remove such a passkey and add
it again.

The button shows only if at least one passkey of the instance can be used this
way and the browser supports passkeys.

### After the password

The code page offers **Confirm with a passkey** above the code
field. You can still use a code from the app or a recovery code instead. A
wrong passkey counts like a wrong code: after five wrong tries the step is
locked for 15 minutes. You get an email when a passkey is added or removed.

Remove a passkey on the same page with your current password. A browser
without passkey support shows a hint; the code works as before.

A passkey is tied to the host name of your instance (`URL_HOST`). If the
operator changes the address, the old passkeys stop working; sign in with a
code and add them again. After a change of `SECRET_KEY_BASE`, add the passkeys
again to sign in without a password. With `TWO_FACTOR=required`, a passkey
counts only if the device checked you too (PIN, fingerprint or face); the page
asks for that.

A new password does not remove passkeys. After a password reset, the page
lists the passkeys that sign in without a password, with their name and dates.
Remove every one that you do not know. Removing it on that page also signs out
everybody who is signed in to the account. You also find your passkeys under
**Passkeys** in your account; removing one there signs nobody out, a new
password does. You get an email whenever a passkey is added.

## Recovery codes

If you lose your phone or the app, enter one of your recovery codes on the
code page instead of the six-digit code. Upper or lower case and the dash do
not matter. Each recovery code works once, and you get an email when one was
used.

The account page shows how many codes are left. **Create new recovery codes**
replaces all old codes; it asks for your password and a current code.

## Turn it off

On the same page, enter your password and a current code (or a recovery
code) and choose **Turn off two-factor sign-in**. You get an email about it.

## Wrong passwords

After five wrong passwords for an email address, sign-in is paused for five
minutes, even with the right password. Each further pause within a short
time doubles, up to one hour. The account owner gets an email when a pause
starts (at most one an hour). If that was not you, change your password and
turn on two-factor sign-in. Details: ADR 0013, "Brake for wrong passwords".

## Wrong codes

After five wrong codes, the code step is locked for 15 minutes, even with the
right code. You get an email, because someone who reaches the code step knows
your password. If that was not you, change your password.

## Changing the password

A password reset by email changes only the password. Two-factor sign-in stays
on, and the next sign-in asks for a code as usual.

Changing the password in the account settings asks for your current password
and, with two-factor sign-in on, a current code (or a recovery code). Wrong
codes count towards the lock. Other sessions of your account end; the
current one continues. You get an email about the change. If you signed in
with a code from the app a moment ago, wait for the next code: each code
works only once.

## New phone, lost app or key change on the server

Sign in with a recovery code. On the two-factor page, under **Set up a new
authenticator entry**, enter your password and another unused recovery
code, add the new entry in your app and confirm it with a code. The old
entry and the old recovery codes stop working, and you get ten new recovery
codes. This also works when two-factor sign-in is required on the instance,
where it cannot be turned off.

If the operator changed `SECRET_KEY_BASE`, EventLetter can no longer read the
key of your app entry and codes from the app stop working; the page then
says so. Use the same steps. If you have no recovery codes left, ask the
operator (see below).

## Lost phone and recovery codes

Ask the operator of your instance. The operator can turn the second factor
off for your account; then you sign in with your password and set it up
again.

## For operators

### Setting

`TWO_FACTOR` in `.env` ([configuration.md](configuration.md)):

- `optional` (default): every user decides.
- `required`: users without a second factor are led through the setup after
  their password at the next sign-in and get in only after it is done. Users
  cannot turn it off in their account.
  Switch to `required` only after every user has set up a second factor:
  otherwise whoever signs in first with a password sets it up for an account
  that has none.
- `off`: no code step and no setup. Stored second factors are kept and work
  again when you switch back.

### Reset for a user

If a user lost both the phone and the recovery codes, an instance
administrator can remove the second factor of that account in the user
management: the key button next to the user opens a page with the email
address of the account. The administrator confirms with their own password
and their own code. An administrator who does not use two-factor sign-in
is refused and asked to set it up first, so a stolen password alone is not
enough. The own account cannot be reset there. At most ten attempts per
administrator in 15 minutes are allowed.

The reset deletes the secret, the passkeys and the recovery codes, ends all sessions of
the user and sends them an email. The log notes which administrator reset
which user, by id, without email addresses or secrets. The user then signs
in with the password and sets up two-factor sign-in again (with
`TWO_FACTOR=required` right at the next sign-in).

The operator can do the same on the server, for example with
`TWO_FACTOR=off` or when no administrator can sign in:

```sh
docker compose exec app /opt/app/bin/keila rpc \
  'Keila.TwoFactor.Release.reset("member@example.org")'
```

The command prints what it did and has the same effect as the button.
Check who is asking before you reset a second factor, for example by phone
or in person.

### Keys and backups

- The secrets are stored encrypted with a key derived from `SECRET_KEY_BASE`.
  If `SECRET_KEY_BASE` changes, codes from the apps stop working; users then
  sign in with a recovery code and set up a new entry with their password
  and another recovery code (see "New phone, lost app or key change on the
  server"), also
  with `TWO_FACTOR=required`. Users without recovery codes need the reset
  command. A backup
  can only be restored with the same `SECRET_KEY_BASE` if the second factors
  are to keep working.
- Keila's administrator function "sign in as this user" starts a session for
  another user without asking for that user's code. The administrator enters
  their own password again, with two-factor sign-in also a code, and the step is
  written to the log.

### Logs

Sign-in codes, recovery codes, passwords, access codes and link tokens in
form fields and URL parameters appear as `[FILTERED]` in the application log,
also with `LOG_LEVEL=debug`. The path of a request is logged as it is. The
personal links of events and polls carry the participant id and a signature
in the path, so they can appear in the access log of EventLetter or of a
reverse proxy in front of it. Keep these logs only as long as you need them,
and only give people access who may see participants' links.
