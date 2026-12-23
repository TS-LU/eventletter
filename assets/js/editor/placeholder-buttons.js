// Buttons with `data-insert-text` insert their text at the cursor of the field
// that was used last (see insert-at-cursor.js). Without such a field, the help
// text of the group says what to do until something is inserted.

import { insertAtCursor } from "./insert-at-cursor.js"

const buttonOf = (event) => event.target instanceof Element && event.target.closest("[data-insert-text]")

// The field keeps its focus and its selection. The visual editor ends the
// editing of a text on any mousedown that reaches the document, so it stops here.
document.addEventListener("mousedown", (event) => {
  if (!buttonOf(event)) return
  event.preventDefault()
  event.stopPropagation()
}, true)

document.addEventListener("click", (event) => {
  const button = buttonOf(event)
  if (!button) return
  const inserted = insertAtCursor(button.dataset.insertText)
  const help = button.closest("[data-placeholder-buttons]")?.querySelector("[data-note]")
  if (help) help.textContent = inserted ? help.dataset.help : help.dataset.note
})

// The buttons need this script, so they are hidden without it
document.querySelectorAll("[data-placeholder-buttons]").forEach((group) => {
  group.hidden = false
})
