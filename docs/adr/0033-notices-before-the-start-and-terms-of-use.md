# 0033. Notes before the start and the operator's terms of use

- Status: Accepted
- Date: 2026-12-13

## Context

EventLetter is licensed under the GNU Affero General Public License (AGPL).
The licence gives everybody the right to run, change and pass on the software
and forbids adding further restrictions (sections 7, 9 and 10). Terms of use
that the installer has to accept before the software works would be such a
restriction.

At the same time the person who installs an instance should know that they
become the controller of the personal data in it, with the duties that follow,
and an operator who runs a service for other people may want terms of use of
their own for the accounts of that service.

## Decision

- **Notes before the start, no terms.** The first administrator reads the page
  "Important notes before the start" once. The text is information: what
  running an instance means, the typical duties of an operator, what the
  software does by default, the source code link and the missing warranty. It
  says that it adds no terms of use and does not limit the rights under the
  AGPL. It contains no prohibition and no duty of its own.
- **Acknowledgement, not agreement.** The box says "I have taken note of these
  notes". The words "understood" and "accept" are not used. The record
  (`notice_acknowledgements`) holds the kind, the version (a digest of the
  English text), the hash of the text that was shown, the language, the time
  and the account; the email address stays when the account is deleted.
- **Read to the end.** A scroll area that has to be scrolled before the box can
  be ticked. Release does not rely on seeing the scrolling: the area is
  focusable, a link jumps to the end, the box is available at once when the
  text fits or no script runs, and the server checks the box and the hash
  either way.
- **Where it applies.** Only administrators, and only on screens behind the
  sign-in (`KeilaWeb.InstallNoticePlug`, called by `RequireAuthPlug`). Public
  pages and the API are not affected. One acknowledgement is enough for the
  instance; a changed English text asks again. The demo instance shows nothing.
  Existing instances show the page once after the update.
- **Operator's terms.** A file at `TERMS_FILE` makes the registration of an
  account show the operator's terms with the same technique. The tick is
  required, checked on the server and recorded. Without the file there is no
  step. Public registration for events has no terms and no "accept"; it keeps
  the privacy notice of ADR 0032.
- **Texts.** English, German, French and Luxembourgish are Markdown files in `priv/notices/`;
  other languages fall back to English. The privacy
  statements in the notes are not legal advice, and
  nothing says that an instance complies with the GDPR.
- **Managed instances.** Where somebody else runs the instance, `MANAGED_SERVICE`
  selects the files `install_managed.*.md`, which address the person who manages
  it and name what the provider takes care of. They have a version of their own.

## Consequences

- An installer who does not want to read the notes cannot be forced to agree
  to anything; the page is a gate for the administrator's own convenience of
  knowing, not a licence condition. Anybody can still run the software.
- Operators who need terms for their users write them themselves; EventLetter
  does not ship terms.
- A test setting switches the page off in the test suite, because every
  administrator of a test would otherwise be sent there.
