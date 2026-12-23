# Notice

## Origin

EventLetter is a modified version of **Keila**, an open source newsletter tool.

- Upstream project: https://github.com/pentacent/keila
- Upstream copyright: Pentacent (Philipp Schmieder) and the Keila contributors
- Upstream license: GNU Affero General Public License, version 3 or later
- Base version: Keila 0.40.2 (`d5f83d3`)

The full upstream history is kept in this repository. The `upstream` branch
mirrors the upstream release that EventLetter is based on.

## EventLetter

- Author and maintainer: Tom Schockmel, <https://github.com/TS-LU>
- Copyright of the EventLetter changes: Tom Schockmel and the EventLetter contributors

## Changes

EventLetter changes the upstream code. All changes are listed in
[CHANGELOG.md](CHANGELOG.md) and can be seen in the Git history.
The upstream changelog is kept unchanged in
[CHANGELOG.keila.md](CHANGELOG.keila.md).

## Not included

The following upstream parts are not covered by the AGPL and are **not**
part of EventLetter:

- The Keila logo
- The `extra/` directory (Keila Cloud code)

EventLetter is not affiliated with or endorsed by Pentacent.
"Keila" refers to the upstream project only.

## Third-party software

The bundles of the visual editor (`priv/static/js/visual-editor.js` and
`priv/static/js/fill-in.js`, built from `assets/js/visual-editor.js` and
`assets/js/fill-in.js`) contain these libraries. The bundles are built during
the release and are not kept in the repository.

| Library | Version | License | Copyright |
| --- | --- | --- | --- |
| [GrapesJS](https://github.com/GrapesJS/grapesjs) | 0.23.9 | BSD-3-Clause | 2017-current, Artur Arseniev |
| [grapesjs-mjml](https://github.com/GrapesJS/mjml) | 1.0.8 | BSD-3-Clause | 2017-current, Artur Arseniev |
| [mjml-browser](https://github.com/mjmlio/mjml) | 4.18.0 | MIT | 2016 Mailjet SAS |
| [Tiptap](https://github.com/ueberdosis/tiptap) (`@tiptap/core`, `@tiptap/pm`, `@tiptap/starter-kit` and its extensions) | 3.35.2 | MIT | 2025, Tiptap GmbH |
| [ProseMirror](https://prosemirror.net) (`prosemirror-*` packages, used by Tiptap) | see `assets/package-lock.json` | MIT | 2015-2017, Marijn Haverbeke and others |

The BSD-3-Clause license of GrapesJS and grapesjs-mjml (the name in the
third condition is "GrapesJS"):

```text
Copyright (c) 2017-current, Artur Arseniev
All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

- Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.
- Redistributions in binary form must reproduce the above copyright notice, this
  list of conditions and the following disclaimer in the documentation and/or
  other materials provided with the distribution.
- Neither the name "GrapesJS" nor the names of its contributors may be
  used to endorse or promote products derived from this software without
  specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

The MIT licenses of mjml-browser, Tiptap and ProseMirror are part of their
packages in `assets/node_modules`.

The archive PDF is laid out with [Typst](https://github.com/typst/typst)
through the Hex package [`typst`](https://github.com/hermanverschooten/typst)
0.4.5 (Apache-2.0). The package
brings its fonts, which are part of the image; its precompiled library is
fetched when the image is built. The fonts keep their own free licenses; the
PDF uses IBM Plex Sans (SIL Open Font License 1.1, IBM Corp.).

Markdown is rendered with [MDEx](https://github.com/leandrocp/mdex) (MIT,
Leandro Pereira), which uses the Rust library
[comrak](https://github.com/kivikakk/comrak) (BSD-2-Clause, Asherah Connor and
the comrak contributors). Its precompiled library is fetched when the image is
built.

Recurring entries of a calendar are worked out with
[ical](https://github.com/expothecary/ical) 3.2.2 (MIT, Louis Pilfold, Aaron
Seigo, Max Salminen and contributors).

## License

EventLetter, including all changes, is licensed under the GNU Affero General
Public License, version 3 or later. See [LICENSE.md](LICENSE.md).

If you run a modified version of EventLetter on a server and let others use it
over a network, the AGPL requires you to offer them the source code of your
version.
