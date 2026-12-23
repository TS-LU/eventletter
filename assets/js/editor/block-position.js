// Where a block, such as an inserted event, goes in the source of an email:
// after the paragraph or section with the cursor, else at the end, before the
// signature and the unsubscribe link. Every function returns one insertion,
// `{ at, insert }`, so that taking the inserted text out again restores the
// source. The sources can hold Liquid and are not parsed as XML.

const mask = (text, pattern) => text.replace(pattern, (match) => " ".repeat(match.length))
const maskComments = (text) => mask(text, /<!--[\s\S]*?-->/g)

const smallestAround = (spans, offset) =>
  spans
    .filter(({ start, end }) => start <= offset && offset <= end)
    .sort((a, b) => a.end - a.start - (b.end - b.start))[0]

export const applyInsertion = (source, { at, insert }) => source.slice(0, at) + insert + source.slice(at)

/** Takes the inserted text out, or returns null when it was changed since. */
export function removeInsertion(source, { insert }) {
  const at = source.indexOf(insert)
  if (at < 0 || source.indexOf(insert, at + 1) >= 0) return null
  return source.slice(0, at) + source.slice(at + insert.length)
}

/* ---- Plain text and Markdown ---- */

// With an empty line before and after
const paragraphAt = (text, at, block) => {
  const before = text.slice(0, at)
  const after = text.slice(at)
  const lead = before.trim() === "" ? "" : "\n".repeat(Math.max(0, 2 - /\n*$/.exec(before)[0].length))
  const tail = after.trim() === "" ? "\n" : "\n".repeat(Math.max(0, 2 - /^\n*/.exec(after)[0].length))
  return { at, insert: lead + block + tail }
}

export function insertIntoText(text, block, offset = null) {
  const closing = [text.lastIndexOf("\n-- \n"), text.lastIndexOf("\n--\n")].map((i) => (i < 0 ? -1 : i + 1))
  const unsubscribe = text.search(/\{\{\s*unsubscribe_link/)
  if (unsubscribe >= 0) closing.push(paragraphStart(text, unsubscribe))
  const found = closing.filter((i) => i >= 0)
  const end = found.length > 0 ? Math.min(...found) : text.length

  if (offset === null || offset >= end) return paragraphAt(text, end, block)
  const gap = /\n[ \t]*\n/.exec(text.slice(offset))
  const at = gap ? offset + gap.index : text.length
  return paragraphAt(text, Math.min(at, end), block)
}

const paragraphStart = (text, offset) => {
  const before = text.slice(0, offset)
  const gaps = [...before.matchAll(/\n[ \t]*\n/g)]
  const last = gaps[gaps.length - 1]
  return last ? last.index + last[0].length : 0
}

/* ---- MJML ---- */

const ATTRS = `(?:"[^"]*"|'[^']*'|[^"'>])*?`
const SECTION = new RegExp(`<mj-(section|hero)\\b${ATTRS}(?:/>|>[\\s\\S]*?</mj-\\1>)`, "g")
const CONTENT = new RegExp(
  `<mj-(text|button|image|divider|spacer|table|social|raw|navbar|accordion|carousel)\\b${ATTRS}(?:/>|>[\\s\\S]*?</mj-\\1>)`,
  "g"
)
const FOOTER = /unsubscribe_link|eventletter-footer/

const spansOf = (source, pattern, from = 0) =>
  [...source.matchAll(pattern)]
    .map((match) => ({ start: match.index, end: match.index + match[0].length, text: match[0] }))
    .filter(({ start }) => start >= from)

const ENTITIES = { "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": '"', "&#39;": "'", "&nbsp;": " " }

/** The words of a text, to compare a part of the email with the signature. */
export const wordsOf = (html) =>
  html
    .replace(/<[^>]*>/g, " ")
    .replace(/&(?:amp|lt|gt|quot|#39|nbsp);/g, (entity) => ENTITIES[entity])
    .replace(/\s+/g, " ")
    .trim()

// The signature of the project when it closes a section with one column: the
// section is then divided, so that the block comes before the signature.
const beforeSignature = (section, signature) => {
  if (!signature || !signature.trim()) return null
  const parts = spansOf(section.text, CONTENT)
  const last = parts[parts.length - 1]
  if (!last || parts.length < 2 || wordsOf(last.text) !== wordsOf(signature)) return null
  const columns = section.text.match(/<mj-column\b[^>]*>/g) || []
  if (columns.length !== 1) return null
  const open = new RegExp(`^<mj-section\\b${ATTRS}>`).exec(section.text)
  if (!open) return null
  return {
    at: section.start + last.start,
    close: "</mj-column>\n</mj-section>\n",
    open: `\n${open[0]}\n${columns[0]}\n`
  }
}

const afterSection = (section, block, signature) => {
  const split = beforeSignature(section, signature)
  if (split) return { at: split.at, insert: split.close + block.content + split.open }
  return { at: section.end, insert: "\n" + block.content }
}

export function insertIntoMjml(source, block, offset = null, signature = "") {
  const mjml = maskComments(source)
  const body = /<mj-body\b[^>]*>/.exec(mjml)
  const from = body ? body.index + body[0].length : 0
  const sections = spansOf(mjml, SECTION, from)
  const parts = spansOf(mjml, CONTENT, from)

  // A slot inside a column takes no sections
  if (!body && sections.length === 0 && parts.length > 0) {
    const footer = parts.find(({ text }) => FOOTER.test(text))
    const part = offset === null ? null : smallestAround(parts, offset)
    if (part && part !== footer) return { at: part.end, insert: "\n" + block.parts }
    if (footer) return { at: footer.start, insert: block.parts + "\n" }
    return { at: parts[parts.length - 1].end, insert: "\n" + block.parts }
  }

  const footer = sections.filter(({ text }) => FOOTER.test(text)).pop()
  const section = offset === null ? null : smallestAround(sections, offset)
  if (section && section !== footer) return afterSection(section, block, signature)

  if (footer) {
    const previous = sections[sections.indexOf(footer) - 1]
    if (previous && beforeSignature(previous, signature)) return afterSection(previous, block, signature)
    return { at: footer.start, insert: block.content + "\n" }
  }

  const end = body ? mjml.lastIndexOf("</mj-body>") : -1
  return end >= 0 ? { at: end, insert: block.content + "\n" } : { at: source.length, insert: "\n" + block.content + "\n" }
}

/* ---- HTML ---- */

const BLOCKS = new Set(["p", "div", "table", "ul", "ol", "dl", "blockquote", "pre", "section", "article", "header", "footer", "main", "center", "h1", "h2", "h3", "h4", "h5", "h6"])
// A block cannot stand directly in these
const NO_BLOCKS = new Set(["p", "h1", "h2", "h3", "h4", "h5", "h6", "pre", "ul", "ol", "dl", "table", "tbody", "thead", "tr"])
const VOID = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"])

const htmlBlocks = (source) => {
  const html = mask(maskComments(source), /<(script|style|title)\b[\s\S]*?<\/\1>/gi)
  const tag = /<(\/?)([a-zA-Z][\w-]*)((?:"[^"]*"|'[^']*'|[^"'>])*)>/g
  const open = []
  const found = []
  let match
  while ((match = tag.exec(html))) {
    const name = match[2].toLowerCase()
    if (VOID.has(name) || match[3].endsWith("/")) continue
    if (!match[1]) {
      open.push({ name, start: match.index })
      continue
    }
    let index = open.length - 1
    while (index >= 0 && open[index].name !== name) index -= 1
    if (index < 0) continue
    const element = open[index]
    open.length = index
    const allowed = !open.some((parent) => parent.name === "p") && !NO_BLOCKS.has(open[index - 1]?.name)
    if (BLOCKS.has(name) && allowed) found.push({ start: element.start, end: match.index + match[0].length })
  }
  return found
}

export function insertIntoHtml(source, block, offset = null) {
  const blocks = htmlBlocks(source)
  const unsubscribe = source.search(/\{\{\s*unsubscribe_link/)
  const footer = unsubscribe < 0 ? null : smallestAround(blocks, unsubscribe)
  const around = offset === null ? null : smallestAround(blocks, offset)

  if (around && around !== footer) return { at: around.end, insert: "\n" + block.content }
  if (footer) return { at: footer.start, insert: block.content + "\n" }
  const end = source.toLowerCase().lastIndexOf("</body>")
  return end >= 0 ? { at: end, insert: block.content + "\n" } : { at: source.length, insert: "\n" + block.content + "\n" }
}
