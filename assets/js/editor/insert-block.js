// Inserting a whole block, such as an event, into the editor that is open.
//
// Unlike `insert-at-cursor.js`, a block never goes into the middle of a
// sentence or into the subject: it goes after the paragraph or section with
// the cursor, or to the end of the text when the cursor was somewhere else.
//
// Editors register with `registerBlockTarget(element, insert)`. `insert` gets
// `(block, { atCursor, signature })` and returns false when it could not
// insert, else `{ undo }`; `undo` is a function only for editors without an
// undo of their own and returns false when the block was changed since.
// Plain text fields need no registration.

import { insertIntoText } from "./block-position.js"

const targets = new Set()
let lastElement = null

const isVisible = (element) => element.isConnected && element.getClientRects().length > 0

export function registerBlockTarget(element, insert) {
  const target = { element, insert }
  targets.add(target)
  element.addEventListener("focusin", () => {
    lastElement = element
  })
  return {
    // For editors whose focus stays inside an iframe, such as GrapesJS
    activate() {
      lastElement = element
    },
    remove() {
      targets.delete(target)
    }
  }
}

const isTextField = (element, root) =>
  element instanceof HTMLTextAreaElement &&
  root.contains(element) &&
  ![...targets].some((target) => target.element.contains(element))

// As if it was typed, so that the browser can undo it
const replaceSelection = (field, text) => {
  if (document.execCommand("insertText", false, text)) return
  field.setRangeText(text, field.selectionStart, field.selectionEnd, "end")
  field.dispatchEvent(new Event("input", { bubbles: true }))
}

const textTarget = (field) => ({
  element: field,
  insert(block, { atCursor }) {
    const { at, insert } = insertIntoText(field.value, block.content, atCursor ? field.selectionEnd : null)
    field.focus()
    field.setSelectionRange(at, at)
    // A field scrolls to the cursor only when it gets the focus
    field.blur()
    field.focus()
    replaceSelection(field, insert)
    field.dispatchEvent(new Event("change", { bubbles: true }))
    return {}
  }
})

/** Inserts into the editor below `root`; see above for the result. */
export function insertBlock(root, block, options = {}) {
  const open = [
    ...[...targets].filter(({ element }) => root.contains(element) && isVisible(element)),
    ...[...root.querySelectorAll("textarea")].filter((field) => isTextField(field, root) && isVisible(field)).map(textTarget)
  ].sort((a, b) => (a.element.compareDocumentPosition(b.element) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1))

  const used = open.find(({ element }) => element === lastElement)
  const target = used || open[0]
  return target ? target.insert(block, { ...options, atCursor: Boolean(used) }) : false
}

if (typeof document !== "undefined") {
  document.addEventListener("focusin", ({ target }) => {
    if (target instanceof HTMLTextAreaElement && ![...targets].some(({ element }) => element.contains(target))) {
      lastElement = target
    }
    // The subject
    if (target instanceof HTMLInputElement && target.matches("[data-insert-target]")) lastElement = null
  })

  // For the editors that are bundles of their own
  window.EventletterBlocks = { registerBlockTarget }
}
