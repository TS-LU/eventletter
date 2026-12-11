# Two-factor sign-in

With two-factor sign-in, a password alone is not enough to get into an
account. After the password, Eventletter asks for a six-digit code from an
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
5. Eventletter shows ten recovery codes. Print them or keep them in your
   password manager. They are shown only once.

You get an email confirming that two-factor sign-in is on.

## Sign in

Enter your email address and password as before. On the next page, enter the
code that your app shows. The page is valid for five minutes; after that you
start again with the password.

A code works once. If it was just used, wait for the next one.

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

## Wrong codes

After five wrong codes, the code step is locked for 15 minutes, even with the
right code. You get an email, because someone who reaches the code step knows
your password. If that was not you, change your password.

## Changing the password

A password reset by email changes only the password. Two-factor sign-in stays
on, and the next sign-in asks for a code as usual. Changing the password in
the account settings keeps your current session.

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

If a user lost both the phone and the recovery codes, remove the second
factor of that account:

```sh
docker compose exec app /opt/app/bin/keila rpc \
  'Keila.TwoFactor.Release.reset("member@example.org")'
```

The command prints what it did, and the user gets an email that two-factor
sign-in was turned off. Check who is asking before you do this, for example
by phone. There is no reset in the web interface, so a stolen administrator
session cannot remove other users' second factor.

### Keys and backups

- The secrets are stored encrypted with a key derived from `SECRET_KEY_BASE`.
  If `SECRET_KEY_BASE` changes, codes from the apps stop working; users then
  sign in with a recovery code and set up the second factor again. A backup
  can only be restored with the same `SECRET_KEY_BASE` if the second factors
  are to keep working.
- Keila's administrator function "sign in as this user" starts a session for
  another user without asking for that user's code. It is only available to
  administrators who are already signed in.
