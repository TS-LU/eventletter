// The PDF of the archive (ADR 0026). Everything shown comes from data.json as
// plain strings, so nothing a person typed is read as Typst markup. This file
// holds no placeholders and must stay that way.
#let data = json("data.json")

#set document(title: data.title, date: none)
#set page(
  paper: "a4",
  margin: (x: 2cm, top: 2cm, bottom: 2.2cm),
  footer: context [
    #set text(8pt, fill: rgb("#555555"))
    #data.footer #h(1fr) #counter(page).display("1 / 1", both: true)
  ],
)
#set text(font: "IBM Plex Sans", size: 10pt, lang: data.lang)
#set table(stroke: 0.5pt + rgb("#bbbbbb"), inset: 5pt)
#show heading.where(level: 1): set text(17pt)
#show heading.where(level: 2): it => block(above: 1.6em, below: 0.9em, text(13pt, it.body))
#show heading.where(level: 3): it => block(above: 1.2em, below: 0.7em, text(11pt, it.body))

#let lines(value) = value.split("\n").map(line => [#line]).join(linebreak())

#let pairs(rows) = table(
  columns: (auto, 1fr),
  ..rows.map(row => ([*#row.at(0)*], lines(row.at(1)))).flatten(),
)

#let render(part) = {
  if part.type == "pairs" { pairs(part.rows) }
  if part.type == "table" {
    set text(if part.header.len() > 5 { 8pt } else { 10pt })
    table(
      columns: (1fr,) + (auto,) * (part.header.len() - 1),
      // Wide tables, such as the emails of a dossier, keep all their columns.
      inset: if part.header.len() > 5 { 3pt } else { 5pt },
      table.header(..part.header.map(cell => [*#cell*])),
      ..part.rows.flatten().map(cell => [#cell]),
    )
  }
  if part.type == "heading" { heading(level: 3, part.text) }
  if part.type == "text" {
    for paragraph in part.paragraphs { par(lines(paragraph)) }
  }
  if part.type == "note" { text(8.5pt, fill: rgb("#555555"), part.text) }
}

#text(9pt, fill: rgb("#555555"), data.kind)

#heading(level: 1, data.title)

#pairs(data.meta)

#for section in data.sections {
  heading(level: 2, section.heading)
  for part in section.blocks { render(part) }
}

// The files travel with the document, and their pages follow it.
#for file in data.files {
  pdf.attach(file.name, read(file.asset, encoding: none), mime-type: file.mime, relationship: "source")
}

#for file in data.attachments {
  pdf.attach(file.name, read(file.asset, encoding: none), mime-type: "application/pdf", relationship: "supplement")
}

#for file in data.attachments {
  for number in range(1, file.pages + 1) {
    page(
      margin: (top: 1.6cm, rest: 0.8cm),
      header: text(8pt, fill: rgb("#555555"))[#file.caption #h(1fr) #str(number) / #str(file.pages)],
      footer: none,
      image(file.asset, page: number, width: 100%, height: 100%, fit: "contain"),
    )
  }
}
