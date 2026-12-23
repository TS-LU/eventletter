# 0013. Two-factor sign-in

- Status: Accepted
- Date: 2026-12-11

## Context

Keila signs a user in with email and password only. Whoever knows the
password of an organiser can read the member list, export contacts and send
campaigns and invitations to all members. Passwords get reused and phished;
clubs share devices. Keila itself has no second factor and no limit on
sign-in attempts.

An instance of EventLetter holds personal data of club members (names, email
addresses, replies). A second factor is the most effective single step to
protect it.

Constraints:

- ADR 0008: own modules, few and marked changes to Keila files.
- Small clubs run the instance themselves. The second factor must not need an
  outside service (no SMS gateway, no paid API) and must work on any phone.
- Nobody may be locked out for good by an upgrade. The feature starts as an
  option per user; the operator decides later whether it becomes required.

## Options

1. **One-time codes from an authenticator app (TOTP, RFC 6238)** plus
   recovery codes. Works offline with any common app (Aegis, 2FAS, Google
   Authenticator, Microsoft Authenticator, Bitwarden, 1Password). No outside
   service, small code, well understood.
2. **Codes by email.** No app needed, but the second factor then lives in
   the same mailbox that can already reset the password, so it adds little.
   Also depends on mail delivery at the moment of sign-in.
3. **Codes by SMS.** Needs a paid gateway, phone numbers of organisers, and
   SMS is open to SIM swapping. Not suitable for a self-hosted club tool.
4. **Passkeys (WebAuthn).** Strongest against phishing, but needs a larger
   library, a different setup flow per browser and device, and more support
   effort. A good next step after TOTP, not the first one.
5. **Sign-in through an external identity provider (OpenID Connect).** Moves
   the whole sign-in, including second factors, to a central provider. Useful
   for operators who already run one, but it is a different feature (single
   sign-on) and not every club has such a provider.

## Decision

Option 1: TOTP with recovery codes, optional per user by default. Passkeys
(option 4) and sign-in through an OpenID Connect provider (option 5) stay on
the list for later releases and are not ruled out by this design.

### Setting

`TWO_FACTOR` in the environment:

| Value | Meaning |
|---|---|
| `optional` (default) | Every user can turn the second factor on in the account settings |
| `required` | Users without a second factor are sent to the setup after the password and get no session before it is done |
| `off` | No setup and no code step. Existing secrets stay stored, so switching back to `optional` restores them |

The required mode is built in the third pull request but stays off unless
the operator sets it.

### Setup

In the account settings, after entering the current password:

1. The server creates a random 160-bit secret and shows it as a QR code and
   as text for manual entry. The secret is kept only in the setup state until
   it is confirmed.
2. The user enters a current code from the app. Only a valid code saves the
   secret.
3. The server shows ten recovery codes once, with a hint to print or store
   them. They are not shown again; the user can create a new set, which
   replaces the old one.

Turning the second factor off needs the password and a current code or a
recovery code.

Since 0.3.6 the setup is bound to the session that entered the password: the
session keeps the id of the setup, and only with this id is the secret shown
again or the setup confirmed. A setup expires after 15 minutes. Another
session of the same user, or a new setup elsewhere, cannot see or finish it.
At sign-in with `TWO_FACTOR=required` the same binding applies.

### Sign-in

1. Email and password are checked as before by Keila.
2. If the user has no second factor, the session starts as before.
3. Otherwise no session is started. The server creates a short-lived state
   for the code step: a Keila token with its own scope, valid for five
   minutes, stored only as a hash in the database, its key in the signed
   session cookie. The state holds only the user id.
4. The code page asks for a six-digit code or a recovery code. With a valid
   code the state is deleted and the normal `web.session` starts. An expired
   or unknown state leads back to the password page. Since 0.3.6 the state is
   locked, the code checked and the state deleted in one database
   transaction; if the state is already gone, for example because a parallel
   request used it, no session starts.

The password step answers the same for unknown users and wrong passwords, as
Keila does today. The code page appears only after a correct password, so it
does not reveal whether an address has an account.

### Codes

- Six digits, 30-second steps, SHA-1, the defaults that every common app
  supports.
- One step before and after the current one is accepted, to allow for clocks
  that are off by a few seconds.
- A code is accepted once. The server stores the last used time step and
  refuses the same or an earlier step (replay).
- Comparison in constant time.

### Recovery codes

- Ten codes of ten characters from an alphabet without look-alike characters,
  shown in two groups of five (`xxxxx-xxxxx`), about 50 bits each.
- Stored only as Argon2 hashes with the parameters Keila uses for passwords.
- Each code works once; using it marks it as used. The account page shows how
  many are left.

### Attempt limit

- Five wrong codes or recovery codes per account lock the code step for 15
  minutes. The check runs before the code is compared, so a locked account
  cannot keep guessing.
- The counter and the lock time are stored in the database and survive a
  restart. A correct code resets the counter.
- A lock affects only the code step. Someone who knows the password can lock
  the code step for 15 minutes, but cannot get in.

With six digits, ±1 step and five tries per 15 minutes, guessing a code takes
on average far longer than a password change by the owner.

### Brake for wrong passwords

Added in 0.3.8 (`Keila.LoginThrottle`, `KeilaWeb.LoginBrake`). Keila only
checks the password; nothing stopped guessing. A captcha was not chosen: the
instance has few accounts, registration is closed, and a captcha would mostly
bother the members.

- Counted per email address and, behind a trusted reverse proxy, per IP
  address, in a window of 15 minutes. Unknown addresses are counted like
  known ones and get the same answer.
- Email address: 5 wrong passwords lock it for 5 minutes. Each further lock
  while the window is open doubles the time, up to 60 minutes. A successful
  sign-in clears the counter. IP address: 30 wrong passwords lock it for 15
  minutes. An IPv6 address counts with its whole /64 network, because one
  connection usually has that many addresses.
- The lock is checked before the password, so a locked address is refused
  even with the right password. The answer says how many minutes are left;
  it takes about as long as a password check.
- Each attempt is reserved in the counters (one transaction with row locks)
  before the password is checked, so parallel requests cannot try more
  passwords than the limit. A correct password gives the reservation back.
- Table `login_throttles` with SHA-256 keys of scope, kind and value: no
  email address or IP address in plain text. Rows quiet for a day are
  deleted.
- The IP address is only taken from `X-Forwarded-For` (last entry) when the
  request comes from a proxy in `TRUSTED_PROXIES` (default `127.0.0.1,::1`).
  Otherwise only the email address counts, so that everyone behind one
  proxy does not share one counter.
- An existing account gets an email when a lock starts, at most one per
  hour, with the time the lock ends and the advice to change the password
  and set up two-factor sign-in. No IP address in the email.
- The "forgot password" form uses its own counters with the same limits
  and no email; a locked address gets the same page, but no reset link.
- Log lines name the hashed key, never the address.

Someone who knows an email address can lock its sign-in for up to an hour
at a time. That is accepted: it does not open the account, the owner is told
by email, and the "forgot password" form has its own counters, so the owner
can still set a new password during a sign-in lock.

### Storing the secret

The TOTP secret is encrypted at rest with AES-256-GCM. The key is derived
from `SECRET_KEY_BASE` with Plug's key generator and a fixed salt that is used
for nothing else. A database dump alone therefore does not reveal the
secrets.

If `SECRET_KEY_BASE` changes, the stored secrets can no longer be read. Users
then sign in with a recovery code and set up the second factor again, or the
operator resets it (see below). Since 0.3.6 the account page offers to
set up a new entry with the password and another unused recovery code, for
a lost phone or an entry that cannot be read, also with
`TWO_FACTOR=required`. The upgrading guide and the backup guide say
so.

### Password reset, other ways into a session

- A password reset changes only the password. It neither skips nor turns off
  the second factor: after the reset the user signs in with the new password
  and a code.
- Changing the password in the account settings needs an active session,
  the current password and, with an active second factor, a current code
  (since 0.3.6). Keila starts a new session after the change and ends the
  others. A taken-over session alone can therefore not lock out the user.
- Keila's admin function "sign in as this user" starts a session for another
  user without that user's code. It is reachable only for an administrator
  who is already signed in (with their own second factor) and stays as it
  is; the user guide names it.
- Keila Cloud's partner function "log in as" (`/partner/users/:id/login`) is
  compiled only with Keila's non-free "extra" code in cloud mode. EventLetter
  builds without that code, so the route does not exist.
- The state of the code step is not a session: its key lives under its own
  session name and token scope, so it opens no page behind the sign-in, no
  LiveView and no API endpoint (the API accepts only project API keys).

### Lockout and reset by the operator

If a user has lost the phone and the recovery codes, the operator can remove
the second factor of one account with a release command, for example
`bin/keila eval 'Keila.TwoFactor.Release.reset("user@example.org")'`. The
command prints what it did.

Since 0.3.8 an instance administrator can also do this in the user
management (`KeilaWeb.TwoFactorResetController`). Small clubs often have no
one with server access at hand, so a lost phone would lock a board member
out for days. Instead of forbidding the reset in the web interface, it
needs a step-up:

- the administrator's own password and own code (the failed-attempt counter
  and lock of the administrator's second factor apply); an administrator
  without an own second factor is refused;
- the own account cannot be reset there;
- at most ten attempts per administrator in 15 minutes, counted before the
  password is checked;
- a confirmation page that shows the email address of the account.

Button and command share `Keila.TwoFactor.reset_by_operator/1`: in one
transaction it deletes the secret and the recovery codes, ends all sessions
and a started code step of the user, and queues an email to the user. The
log line names the ids of administrator and user, no email addresses or
secrets. A stolen administrator session alone is still not enough, because
the step-up asks for password and code again.

### Notices

The user gets an email when the second factor is turned on or off, when a
recovery code was used to sign in, and when the code step was locked after
wrong codes, so an unexpected change or a leaked password is noticed. Since
0.3.6 the job is stored in the same transaction as the change where that is
possible, and a job that cannot be stored is logged.

### Code and data

- Own module `Keila.TwoFactor` with its own schemas, own controller and
  templates in `KeilaWeb`, own Gettext domain `two_factor`.
- New tables:
  - `user_second_factors`: user id (unique), encrypted secret, confirmed at,
    last used time step, failed attempts, locked until, timestamps.
  - `user_recovery_codes`: user id, hash, used at, timestamps.
  Both are deleted with the user.
- Marked changes to Keila files (`# Eventletter:`), listed in
  docs/upstream.md: the branch after the password check in
  `AuthController.post_login`, the routes, the entry in the account page and
  the new token scope `auth.two_factor` in `Keila.Auth.Token`.
- Interface texts in English, German and French. Luxembourgish follows when
  it becomes an interface language (see the roadmap); today Keila's own
  sign-in pages are not available in Luxembourgish either.

### Dependencies

| Package | Use | Licence | State |
|---|---|---|---|
| `nimble_totp` | Create and check TOTP codes, build the `otpauth://` URI | Apache-2.0 | Maintained by Dashbit, 1.0 since 2023, no dependencies besides Erlang's `:crypto` |
| `eqrcode` | Render the setup URI as an SVG QR code on the server | MIT | Released regularly up to November 2026, pure Elixir, no dependencies |

Both licences are compatible with Keila's AGPL-3.0. `qr_code` was also
looked at and not chosen: its BSD-4-Clause licence has the advertising clause,
which does not fit the AGPL. The QR code is rendered on the server, so no
JavaScript library and no outside service sees the secret. Versions are
pinned in `mix.lock` and the release must be older than two weeks when it is
added.

### Delivery

Three pull requests for 0.3.5:

1. This decision record.
2. Core: migration, setup, code step at sign-in, recovery codes, attempt
   limit, notices, tests, translations, user guide.
3. Operation: the `TWO_FACTOR` setting with the required mode built but off,
   the reset command, configuration, upgrading and backup notes.

## Options not chosen

- **Codes by email or SMS:** see options 2 and 3.
- **Remember this device for 30 days:** convenient, but a stolen browser
  would skip the second factor. Can be added later as an operator setting.
- **Limit by IP address:** an additional limit per IP before the password
  check would also slow down password guessing. It belongs to the password
  step, which is Keila's, and gets its own decision.

## Consequences

- Organisers can protect their account against a leaked or guessed password
  with any authenticator app; nothing changes for users who do not turn it on.
- Two new tables and one migration. A backup now also holds the encrypted
  secrets; restoring it needs the same `SECRET_KEY_BASE`.
- Changing `SECRET_KEY_BASE` turns off working codes for everyone who set up
  the second factor. This must be documented clearly.
- Four marked changes to Keila files.
- Support cases for lost phones are handled with recovery codes first and the
  operator command second.
