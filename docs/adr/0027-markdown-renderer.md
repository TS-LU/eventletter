# 0027. MDEx renders Markdown

- Status: Accepted
- Date: 2026-12-13

## Context

Keila renders Markdown with Earmark: the text of Markdown emails, signatures
and some texts of the interface. Earmark is no longer maintained and has an
open advisory without a fixed version (EEF-CVE-2026-48591): values of
attributes are not escaped, so a crafted link can carry a script.

## Options

1. **Wait for Keila.** The advisory stays open for an unknown time.
2. **Filter the HTML of Earmark.** A second parser on top of an unmaintained
   one, and every new way around the filter is ours to find.
3. **MDEx** (MIT). Maintained, follows CommonMark, built on comrak as a native
   library.

## Decision

Option 3, behind one module, `Keila.Markdown`.

- Raw HTML in a Markdown text is kept, as before. Authors of emails use it.
  The public archive shows emails in a sandbox without scripts.
- Tables, strikethrough, links for plain addresses and typographic quotes and
  dashes are switched on to stay close to what Earmark produced.
- Attribute lists (`{: .class}`), an extension of Earmark, are not rebuilt.

## Consequences

- A second native library in the image, downloaded precompiled when it is
  built and checked against the checksums in the Hex package.
- Some rare constructs render differently, see the changelog.
- Keila's renderers call the new module; the places are marked and listed in
  [upstream.md](../upstream.md).
