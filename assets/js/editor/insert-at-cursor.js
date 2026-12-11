// Inserting text at the cursor of the field that was used last: the subject,
// the MJML code editor or the visual editor.
//
// Buttons that insert text, such as placeholders like {{ contact.first_name }},
// call `insertAtCursor(text)` or dispatch the window event
// `eventletter:insert` with `detail: {text}`. A button should prevent the
// default of `mousedown` so that the field keeps its selection.
//
// Fields register themselves:
// - inputs and textareas with the attribute `data-insert-target`
// - editors with `registerInsertTarget(element, insert)`, where `insert`
//   receives the text and returns true when it was inserted

let lastTarget = null

const isConnected = (target) => target && target.element.isConnected

export function registerInsertTarget(element, insert) {
  const target = { element, insert }
  element.addEventListener("focusin", () => {
    lastTarget = target
  })
  return {
    // For editors whose focus stays inside an iframe, such as GrapesJS
    activate() {
      lastTarget = target
    }
  }
}

export function insertIntoInput(input, text) {
  const start = input.selectionStart ?? input.value.length
  const end = input.selectionEnd ?? start
  input.setRangeText(text, start, end, "end")
  input.focus()
  input.dispatchEvent(new Event("input", { bubbles: true }))
  input.dispatchEvent(new Event("change", { bubbles: true }))
  return true
}

const inputTarget = (input) => ({
  element: input,
  insert: (text) => insertIntoInput(input, text)
})

export function insertAtCursor(text) {
  if (!isConnected(lastTarget)) return false
  return lastTarget.insert(text) !== false
}

export function lastInsertTarget() {
  return isConnected(lastTarget) ? lastTarget.element : null
}

if (typeof document !== "undefined") {
  document.addEventListener("focusin", (event) => {
    const field = event.target
    if (field instanceof HTMLElement && field.matches("input[data-insert-target], textarea[data-insert-target]")) {
      lastTarget = inputTarget(field)
    }
  })

  window.addEventListener("eventletter:insert", (event) => {
    const text = event.detail && event.detail.text
    if (typeof text === "string" && text !== "") insertAtCursor(text)
  })

  window.EventletterInsert = { insertAtCursor, registerInsertTarget }
}
