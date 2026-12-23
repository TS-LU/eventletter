// Run with: node assets/js/editor/block-position.test.mjs
import assert from "node:assert"
import {
  applyInsertion,
  insertIntoHtml,
  insertIntoMjml,
  insertIntoText,
  removeInsertion
} from "./block-position.js"

const check = (source, insertion) => {
  const result = applyInsertion(source, insertion)
  assert.equal(removeInsertion(result, insertion), source)
  return result
}

// Text and Markdown
const text = "Hello you!\n\nFirst line\nsecond line.\n\nLast part."
const inText = (source, offset) => check(source, insertIntoText(source, "EVENT\nx", offset))
assert.equal(inText(text, text.indexOf("rst line")), "Hello you!\n\nFirst line\nsecond line.\n\nEVENT\nx\n\nLast part.")
assert.equal(inText(text, null), text + "\n\nEVENT\nx\n")
assert.equal(inText(text, text.length), text + "\n\nEVENT\nx\n")
assert.equal(inText("", null), "EVENT\nx\n")
const withFooter = "Hi.\n\n-- \nThe board\n\nLeave: {{ unsubscribe_link }}"
for (const offset of [null, 1, withFooter.indexOf("board"), withFooter.length]) {
  assert.equal(inText(withFooter, offset), "Hi.\n\nEVENT\nx\n\n-- \nThe board\n\nLeave: {{ unsubscribe_link }}")
}
assert.equal(inText("Hi.\n\nPlease leave here:\n{{ unsubscribe_link }}\n", null), "Hi.\n\nEVENT\nx\n\nPlease leave here:\n{{ unsubscribe_link }}\n")

// MJML
const block = { content: "<mj-section>EVENT</mj-section>", parts: "<mj-text>EVENT</mj-text>" }
const section = (content, attrs = "") => `<mj-section${attrs}><mj-column>${content}</mj-column></mj-section>`
const footer = section('<mj-text><a href="{{ unsubscribe_link }}">x</a></mj-text>', ' css-class="eventletter-footer"')
const mjml = (...parts) => `<mjml><mj-head><mj-text /></mj-head><mj-body width="600px">\n${parts.join("\n")}\n</mj-body></mjml>`
const inMjml = (source, mark, signature) =>
  check(source, insertIntoMjml(source, block, mark === null ? null : source.indexOf(mark), signature))
const order = (source, ...marks) => {
  let from = 0
  for (const mark of marks) {
    const at = source.indexOf(mark, from)
    assert(at >= 0, `"${mark}" is not in its place:\n${source}`)
    from = at + mark.length
  }
}
const two = mjml(section("<mj-text>One</mj-text>"), section("<mj-text>Two</mj-text>"), footer)
order(inMjml(two, "One"), "One", "EVENT", "Two", "unsubscribe_link")
order(inMjml(two, null), "One", "Two", "EVENT", "unsubscribe_link")
order(inMjml(two, "unsubscribe_link"), "One", "Two", "EVENT", "unsubscribe_link")
order(inMjml(two, "<mj-head>"), "One", "Two", "EVENT", "unsubscribe_link")
order(inMjml(mjml(section("<mj-text>One</mj-text>")), null), "One", "EVENT", "</mj-body>")
order(inMjml(mjml("<!-- <mj-section>Old</mj-section> -->", section("<mj-text>One</mj-text>")), "Old"), "Old", "One", "EVENT")
order(inMjml(mjml('<mj-section padding="1px" />', section("<mj-text>One</mj-text>"), section("Two")), "One"), "One", "EVENT", "Two")

// The signature stays below the event
const signed = mjml(section("<mj-text>One</mj-text>\n<mj-text>Tom &amp; Co<br/>The board</mj-text>", ' padding="9px"'), footer)
for (const mark of [null, "One"]) {
  const result = inMjml(signed, mark, "Tom & Co\nThe board")
  order(result, "One", "</mj-section>", "EVENT", '<mj-section padding="9px">', "The board", "unsubscribe_link")
  assert.equal(result.match(/<mj-section\b/g).length, result.match(/<\/mj-section>/g).length)
}
order(inMjml(signed, "One", "Someone else"), "One", "The board", "EVENT", "unsubscribe_link")

// Slots without the frame of the email
order(inMjml(section("<mj-text>One</mj-text>") + "\n" + section("Two"), "One"), "One", "EVENT", "Two")
assert.equal(inMjml("<mj-text>One</mj-text>\n<mj-text>Two</mj-text>", "One"), "<mj-text>One</mj-text>\n<mj-text>EVENT</mj-text>\n<mj-text>Two</mj-text>")

// HTML
const inHtml = (source, mark) =>
  check(source, insertIntoHtml(source, { content: "<div>EVENT</div>" }, mark === null ? null : source.indexOf(mark)))
const html = '<html><head><style>p{}</style></head><body><p>One <b>bold</b></p><ul><li><p>Two</p></li></ul><div>Three</div><div><a href="{{ unsubscribe_link }}">x</a></div></body></html>'
order(inHtml(html, "bold"), "bold</b></p>", "EVENT", "Two")
order(inHtml(html, "Three"), "Three</div>", "EVENT", "unsubscribe_link")
order(inHtml(html, null), "Three", "EVENT", "unsubscribe_link")
order(inHtml(html, "unsubscribe_link"), "Three", "EVENT", "unsubscribe_link")
order(inHtml("<table><tr><td>One</td></tr></table><p>Two</p>", "One"), "One</td></tr></table>", "EVENT", "Two")
order(inHtml("<body>Text</body>", null), "Text", "EVENT", "</body>")
assert.equal(inHtml("Text", null), "Text\n<div>EVENT</div>\n")

// Changed after the insertion: nothing to take out
assert.equal(removeInsertion("abc", { insert: "x" }), null)
console.log("ok")
