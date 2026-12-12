# 0014. Passkeys as a second factor

- Status: Accepted
- Date: 2026-12-12

## Context

Since 0.3.5 a user can protect the sign-in with an authenticator app and
recovery codes (ADR 0013). A passkey (WebAuthn) is the next step: it cannot
be phished, nothing has to be typed, and phones and computers have it built
in. Passkeys are also what many users already know from other sites.

Constraints: ADR 0008 and ADR 0018 (own modules, Keila's sign-in page stays as
it is), the rules of ADR 0013 (intermediate token, lock after wrong tries,
notice emails, `TWO_FACTOR=required`), a small server with no extra services.

## Options

1. **Passkey as a further second factor** next to the authenticator app, after
   the password. Fits the existing flow; no change to Keila's sign-in page.
2. **Passwordless sign-in with passkeys** (discoverable credentials). More
   convenient, but changes Keila's sign-in page and the account model, and
   needs a recovery path for users without a password.
3. **No passkeys.** No work, but the second factor stays an app code.
4. **Write the WebAuthn checks ourselves.** No new dependency, but
   attestation and signature checks are easy to get wrong.

## Decision

Option 1 now; option 2 later and only when asked for. Option 4 is rejected.

- **Library:** `wax_` (WebAuthn for Elixir). Checked on 2026-12-12 on hex.pm and
  GitHub: version 0.7.2 (released 2026-12-08), Apache-2.0, about 800,000
  downloads, one maintainer, repository not archived and pushed to on the day
  of the release. Its dependencies: `cbor` (MIT), `x509` (BSD-3-Clause),
  `asn1_compiler` (MIT) and `jason` (already used). All licences fit AGPL-3.0.
  The library has not been audited independently; the checks we depend on
  (challenge, origin, relying party, signature, counter) are covered by our own
  tests, and we ask for no attestation (`none`), so no vendor certificates are
  involved.
- **Versions:** `wax_` is pinned to `0.7.2` in `mix.exs` (`== 0.7.2`) and
  `cbor`, `x509` and `asn1_compiler` stay at the versions of `mix.lock`
  (1.0.2, 0.9.2, 0.1.1). Updates happen on purpose, never by a plain
  `mix deps.update`. The four packages are part of the monthly maintenance
  day (`asn1_compiler` has had no release since 2017; if it stays unchanged
  and breaks with a newer OTP, the decision is revisited).
- **Browser side:** about 80 lines of our own JavaScript (`navigator.credentials`
  with `create` and `get`), loaded only on the two pages that need it, no CDN.
- **Anchor:** a passkey is added once the second factor is on (authenticator
  app and recovery codes). The row of that factor keeps the lock counter and
  the recovery codes, so a passkey needs no second set of them. At sign-in the
  user then chooses the passkey or the code.
- **Flow:** after the password, the user chooses "Confirm with a passkey" or
  enters a code. The step uses the intermediate token, the lock after wrong
  tries and the notice emails of ADR 0013. A passkey counts as the second
  factor.
- **Tables:** `user_passkeys` (credential id, public key, sign count, name,
  created, last used); a module in the namespace of the two-factor code; an own
  Gettext domain.
- **Relying party:** the host name comes from the configured server address
  (HTTPS). A passkey is bound to that name; a change of the address makes
  passkeys unusable and the instructions say so.
- **`TWO_FACTOR=required`:** a passkey with user verification (device PIN or
  biometrics) counts as the second factor; a passkey without it does not.
- **Recovery:** recovery codes stay. Setting up again is extended, and
  `Keila.TwoFactor.Release.reset` also removes passkeys. The documentation
  recommends two passkeys or one that is synchronised by the platform.
- **Audit:** adding, removing and using a passkey are logged like the other
  security events of ADR 0013.

## Consequences

- One more dependency with three small packages; `mix deps.audit` and the weekly
  dependency audit cover them.
- Users who lose all passkeys and all recovery codes are reset by an
  administrator, as before.
- Passwordless sign-in stays open; nothing in this decision blocks it.

## Plan

Three pull requests: this ADR; the core (schema, module, checks); the
screens, the script and the documentation.

The core has tests with fixed test vectors for the origin, the hash of the
relying party id, the sign count (a counter that does not grow is refused),
the user verification flag, the challenge (used once, expires) and a wrong
signature. The vectors are made by a small helper in the test folder that
builds attestation and assertion with an ES256 key; they do not need a
browser.
