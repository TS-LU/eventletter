// A text that has to be read to the end before it can be acknowledged
// (ADR 0033). The checkbox is released when the end of the text is reached by
// scrolling or the keyboard, with the link "Jump to the end of the text", or
// when the whole text fits on the screen. Without this script the checkbox is
// available at once, and the server checks the form either way.

const MARGIN = 4

function setup(gate) {
  const text = gate.querySelector("[data-notice-text]")
  const box = gate.querySelector("[data-notice-ack]")
  const status = gate.querySelector("[data-notice-status]")
  const jump = gate.querySelector("[data-notice-jump]")
  if (!text || !box) return

  const form = gate.closest("form")
  const submit = form ? form.querySelector("[data-notice-submit]") : null
  const done = gate.dataset.noticeDone
  let released = false

  const sync = () => {
    if (submit) submit.disabled = !box.checked
  }

  const release = () => {
    if (released) return
    released = true
    box.disabled = false
    if (status && done) status.textContent = done
    sync()
  }

  const atEnd = () => text.scrollTop + text.clientHeight >= text.scrollHeight - MARGIN

  box.disabled = true
  sync()
  box.addEventListener("change", sync)

  text.addEventListener("scroll", () => {
    if (atEnd()) release()
  })

  if (jump) {
    jump.addEventListener("click", event => {
      event.preventDefault()
      text.scrollTop = text.scrollHeight
      const end = text.querySelector("[data-notice-end]")
      if (end) end.focus({ preventScroll: true })
      release()
    })
  }

  if (text.scrollHeight <= text.clientHeight + MARGIN) release()
}

function init() {
  document.querySelectorAll("[data-notice-gate]").forEach(setup)
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", init)
} else {
  init()
}
