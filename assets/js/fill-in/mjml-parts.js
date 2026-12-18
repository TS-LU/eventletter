// Finds the parts of an email that the fill-in mode edits (text, button,
// image) in MJML source and changes them in place. Everything else in the
// source stays as it is, byte for byte. The source is not parsed as XML,
// because MJML with Liquid is not valid XML; the parts are located by tag.

const PART =
  /<mj-(text|button)\b((?:"[^"]*"|'[^']*'|[^"'>])*)>([\s\S]*?)<\/mj-\1>|<mj-image\b((?:"[^"]*"|'[^']*'|[^"'>])*?)(\/>|>\s*<\/mj-image>)/g
const FOOTER_SECTION = /<mj-section\b[^>]*eventletter-footer[^>]*>[\s\S]*?<\/mj-section>/
const BODY_OPEN = /<mj-body\b[^>]*>/
// Content that the fill-in mode does not edit
const OTHER_CONTENT =
  /<mj-(social|table|hero|accordion|carousel|navbar|raw|wrapper)\b/g

const ENTITIES = { "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": '"', "&#39;": "'", "&nbsp;": "\u00a0" }

/** Plain text of the inner content of a button: tags dropped, entities decoded. */
export const decodeText = (html) =>
  stripTags(html).replace(/&(?:amp|lt|gt|quot|#39|nbsp);/g, (entity) => ENTITIES[entity])

// Removing one tag must not leave a new one behind, so repeat until nothing
// changes. A "<" without its ">" is text and stays.
const stripTags = (html) => {
  let text = html
  let previous
  do {
    previous = text
    text = text.replace(/<[^<>]*>/g, "")
  } while (text !== previous)
  return text
}

/** Plain text as inner content of a button. */
export const encodeText = (text) =>
  text.replace(/[&<>]/g, (char) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" })[char])

const TEXT_TAGS = new Set(["p", "br", "strong", "b", "em", "i", "a", "ul", "ol", "li"])
const LINK_ATTRS = new Set(["href", "target", "rel"])

/**
 * Whether the form can edit a text without losing anything: only paragraphs,
 * line breaks, bold, italic, links and lists, and no attributes besides the
 * address of a link. Other text is shown as "code view only".
 */
export function isSimpleText(html) {
  const tag = /<\/?([a-zA-Z][\w-]*)([^>]*)>/g
  let match
  while ((match = tag.exec(html))) {
    const name = match[1].toLowerCase()
    if (!TEXT_TAGS.has(name)) return false
    const attrs = [...match[2].matchAll(/([a-zA-Z_:][\w:.-]*)\s*=/g)].map((m) => m[1].toLowerCase())
    if (name === "a" ? attrs.some((a) => !LINK_ATTRS.has(a)) : attrs.length > 0) return false
  }
  return true
}

const decode = (value) => value.replace(/&quot;/g, '"')
const encode = (value) => value.replace(/"/g, "&quot;")

export const getAttr = (attrs, name) => {
  const match = new RegExp(`(?:^|\\s)${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`).exec(attrs)
  return match ? decode(match[1] ?? match[2]) : ""
}

export const setAttr = (attrs, name, value) => {
  const re = new RegExp(`((?:^|\\s)${name}\\s*=\\s*)(?:"[^"]*"|'[^']*')`)
  if (re.test(attrs)) return attrs.replace(re, (_, lead) => `${lead}"${encode(value)}"`)
  return `${attrs} ${name}="${encode(value)}"`
}

// Keep all source offsets stable, including those after non-BMP characters.
const maskComments = mjml => mjml.replace(/<!--[\s\S]*?-->/g, comment => " ".repeat(comment.length))

const bodyStart = (mjml) => {
  const match = BODY_OPEN.exec(mjml)
  return match ? match.index + match[0].length : 0
}

const footerSpan = (mjml) => {
  const match = FOOTER_SECTION.exec(mjml)
  return match ? [match.index, match.index + match[0].length] : null
}

/** The parts in document order, without the locked footer. */
export function findParts(mjml) {
  const searchable = maskComments(mjml)
  const from = bodyStart(searchable)
  const footer = footerSpan(searchable)
  const parts = []
  PART.lastIndex = from
  let match
  while ((match = PART.exec(searchable))) {
    const start = match.index
    const end = start + match[0].length
    if (footer && start >= footer[0] && end <= footer[1]) continue
    if (match[1]) {
      const kind = match[1]
      const attrs = match[2]
      const contentEnd = end - ("</mj-" + kind + ">").length
      parts.push({
        kind,
        start,
        end,
        attrs,
        content: mjml.slice(contentEnd - match[3].length, contentEnd),
        href: kind === "button" ? getAttr(attrs, "href") : ""
      })
    } else {
      const attrs = match[4]
      parts.push({
        kind: "image",
        start,
        end,
        attrs,
        content: "",
        closing: match[5],
        src: getAttr(attrs, "src"),
        alt: getAttr(attrs, "alt"),
        href: getAttr(attrs, "href")
      })
    }
  }
  return parts
}

/** Number of parts that only the code view can edit. */
export function countOther(mjml) {
  mjml = maskComments(mjml)
  const from = bodyStart(mjml)
  const footer = footerSpan(mjml)
  let count = 0
  OTHER_CONTENT.lastIndex = from
  let match
  while ((match = OTHER_CONTENT.exec(mjml))) {
    if (footer && match.index >= footer[0] && match.index < footer[1]) continue
    count += 1
  }
  return count
}

const render = (part) => {
  if (part.kind === "image") {
    let attrs = setAttr(part.attrs, "src", part.src)
    attrs = setAttr(attrs, "alt", part.alt)
    if (part.href || /(?:^|\s)href\s*=/.test(attrs)) attrs = setAttr(attrs, "href", part.href)
    return `<mj-image${attrs}${part.closing ?? " />"}`
  }
  const attrs = part.kind === "button" ? setAttr(part.attrs, "href", part.href) : part.attrs
  return `<mj-${part.kind}${attrs}>${part.content}</mj-${part.kind}>`
}

const splice = (mjml, start, end, text) => mjml.slice(0, start) + text + mjml.slice(end)

/** Writes the changed part (an object from `findParts`) back. */
export const updatePart = (mjml, part) => splice(mjml, part.start, part.end, render(part))

/** Takes a part out, with the line it was on. */
export function removePart(mjml, part) {
  const before = /[ \t]*$/.exec(mjml.slice(0, part.start))[0].length
  const after = /^[ \t]*\r?\n?/.exec(mjml.slice(part.end))[0].length
  return splice(mjml, part.start - before, part.end + after, "")
}

/** Swaps a part with its neighbour (`other`, the part before or after it). */
export function swapParts(mjml, a, b) {
  const [first, second] = a.start < b.start ? [a, b] : [b, a]
  return (
    mjml.slice(0, first.start) +
    mjml.slice(second.start, second.end) +
    mjml.slice(first.end, second.start) +
    mjml.slice(first.start, first.end) +
    mjml.slice(second.end)
  )
}

export const newPart = (kind, label = "") => {
  if (kind === "button") return `<mj-button href="">${label}</mj-button>`
  if (kind === "image") return `<mj-image src="" alt="" />`
  return `<mj-text><p></p></mj-text>`
}

/** Adds a new part after `after` (a part), or at the end before the footer. */
export function addPart(mjml, kind, after = null, label = "") {
  const element = newPart(kind, label)
  if (after) return splice(mjml, after.end, after.end, `\n${element}`)

  const footer = footerSpan(maskComments(mjml))
  const at = footer ? footer[0] : mjml.lastIndexOf("</mj-body>")
  const section = `<mj-section>\n<mj-column>\n${element}\n</mj-column>\n</mj-section>\n`
  if (at < 0) return mjml
  return splice(mjml, at, at, section)
}
