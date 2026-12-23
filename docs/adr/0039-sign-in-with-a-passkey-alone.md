# 0039. Sign-in with a passkey alone

- Status: Accepted
- Date: 2026-12-22

## Context

Since 0.3.10 a passkey is a second factor after the password
([ADR 0014](0014-passkeys.md), which left signing in with a passkey alone
for later). The roadmap now asks for it: a button on the sign-in page, no
email address and no password to type.

The sign-in belongs to the red zone ([ADR 0018](0018-soft-fork-with-zones.md)),
so as little as possible of Keila should change. Nobody may be locked out.

## Options

1. **Passkeys stored on the device (discoverable), no email address.** The
   browser lists the passkeys of the site. Nothing tells an outsider which
   addresses have an account or a passkey.
2. **Email address first, then the passkey.** Also works with passkeys that
   are not stored on the device, but the answer to an address shows whether
   the account has passkeys, unless the server invents credential ids.
3. **Replace the password.** Accounts without a password need a new recovery
   path and change Keila's account model.

## Decision

Option 1.

- **The password stays.** Password, code and recovery codes work as before.
  A passkey is an additional way in, so nobody is locked out by losing one.
- **Who:** a passkey signs in alone only if the browser said at registration
  that it is stored on the device (`credProps.rk`) and the device checked the
  person. Passkeys added before this decision were added as a second step
  only and keep that use; to change it, remove and add them again. Without an
  answer of the browser a passkey counts as a second step.
- **User verification is required** at this sign-in (PIN, fingerprint or
  face), whatever `TWO_FACTOR` says, and checked on the server. The passkey
  then is both factors, and no code follows.
- **Registration** asks for a stored passkey (`residentKey: "preferred"`), so
  security keys without room still work as a second step.
- **Account:** found by the credential id of the answer. The user handle must
  name the same account. The signature, origin, relying party id, challenge
  and sign count are checked as in ADR 0014.
- **Challenge:** valid for five minutes and used once. It belongs to no user,
  so anybody can ask for one; a session keeps only its newest one and expired
  ones are deleted when a new one is made.
- **Lock of the second factor:** applies. A wrong signature for a known
  passkey counts like a wrong code. Credential ids are only known to the
  server and the device (and to someone who already knows the password), so
  an outsider cannot lock an account this way. The brake for wrong passwords
  does not apply: a lock of the address by someone guessing passwords does
  not keep the owner out.
- **Messages:** an unknown passkey and every failed check give the same
  answer. That a passkey only works as a second step is said only after its
  signature was found valid.
- **Offer:** the button is shown if at least one passkey of the instance may
  sign in alone. It is not shown with `TWO_FACTOR=off` or in the demo, and
  the actions refuse then.
- **Password reset** does not remove passkeys, as it does not remove the
  second factor. Whoever resets the password after somebody else had access
  must not overlook that: the page after the reset lists the passkeys that
  sign in without the password, with their name and dates and a button to
  remove each one. That browser may remove them for 15 minutes, until the next
  password change. It can only remove, never add, and the second factor stays.
  Removing a passkey there also ends every session of the account, because one
  may have started with it after the reset. A sign-in holds the account until
  its session is stored, so none slips through. In the account settings,
  removing a passkey leaves the sessions as they are, as before.
  Adding a passkey needs the password and a code and sends an email; the list
  in the account shows every passkey. Turning the second factor off, setting
  it up anew or a reset by an administrator still removes all of them.
- **Code:** own controller, component and functions in `Keila.TwoFactor.Passkeys`;
  in Keila's code one call in the sign-in page, three routes, and one line in
  `AuthController` and one call in its page after a password reset.
- **Data:** column `user_passkeys.sign_in_alone`, default false.

## Consequences

- Whoever can unlock a device with such a passkey, or take over the account
  that synchronises it, gets into EventLetter without the password. That is
  the usual trade of passkeys; the notice email and the list in the account
  make a new passkey visible.
- A change of `SECRET_KEY_BASE` (or of the salt of the ids) changes the user
  handle. Passkeys then no longer sign in alone and are added again; they
  still work as a second step.
- The button may show on the sign-in page of an instance while the visitor
  has no passkey for it.
