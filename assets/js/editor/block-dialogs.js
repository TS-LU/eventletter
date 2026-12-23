// "Insert an event" and "Insert a poll" in the campaign editor
// (`KeilaWeb.CampaignBlocks`): opens the dialog, puts the block into the editor
// and keeps the notes in the send and schedule dialogs up to date.

import { insertBlock } from "./insert-block.js"

const EDITOR = "#campaign-email"
const ANSWER_MS = 8000

const openDialogElement = () => document.querySelector("[data-block-dialog][open]")
const status = (name) => document.querySelector(`#block-status [data-block-${name}]`)

const openDialog = (id) => {
  const element = document.getElementById(id)
  if (!element || element.open) return
  status("message").textContent = ""
  status("undo").hidden = true
  status("failed").hidden = true
  element.showModal()
  element.querySelector("h2").focus()
  // Still there when the server has not answered
  setTimeout(() => {
    const unavailable = element.querySelector("[data-block-unavailable]")
    if (unavailable) unavailable.hidden = false
  }, ANSWER_MS)
}

// The button that opened the dialog of the block inserted last
let opener = null

const insert = ({ block, message }) => {
  openDialogElement()?.close()
  const line = document.getElementById("block-status")
  const root = document.querySelector(EDITOR)
  let result = false
  try {
    result = root && insertBlock(root, block, { signature: line.dataset.signature || "" })
  } catch (error) {
    console.error("The block could not be inserted", error)
  }
  if (!result) {
    status("failed").hidden = false
    return
  }

  window.setUnsavedReminder?.(true)
  status("message").textContent = message
  const undo = status("undo")
  undo.hidden = !result.undo
  undo.onclick = () => {
    if (result.undo() !== false) status("message").textContent = ""
    undo.hidden = true
    opener?.focus()
  }
}

document.addEventListener("click", (event) => {
  const button = event.target.closest?.("[data-block-open]")
  if (button) {
    opener = button
    openDialog(button.dataset.blockOpen)
  }
  // A click beside the dialog
  if (event.target.matches?.("[data-block-dialog]")) event.target.close()
})
window.addEventListener("phx:block-insert", ({ detail }) => insert(detail))

// The notes about inserted events and polls. They may have changed in another
// window, so they are read again when the dialog opens. Which note applies in
// the schedule dialog depends on the date and time chosen there.
export const BlockNotes = {
  mounted() {
    this.onShow = ({ detail }) => {
      if (detail?.dialog === this.el.dataset.mode) this.pushEvent("block-refresh", {})
    }
    window.addEventListener("x-show", this.onShow)
    if (this.el.dataset.mode !== "schedule") return
    this.form = this.el.closest("form")
    this.onChange = () => this.choose()
    // The dialogs stop these events before they bubble
    this.form.addEventListener("input", this.onChange, true)
    this.form.addEventListener("change", this.onChange, true)
    this.choose()
  },

  fields() {
    return ["date", "time"].map((name) => this.form.querySelector(`[name="schedule[${name}]"]`))
  },

  // A new note must not empty the date and time
  beforeUpdate() {
    if (this.form) this.values = this.fields().map((field) => field.value)
  },

  updated() {
    if (!this.form) return
    const values = this.values
    requestAnimationFrame(() => {
      this.fields().forEach((field, i) => {
        if (values?.[i] && !field.value) field.value = values[i]
      })
      this.choose()
    })
  },

  choose() {
    const [date, time] = this.fields().map((field) => field.value)
    const chosen = date && time ? new Date(`${date}T${time}`) : new Date()
    const box = this.el.querySelector("[data-block-notes]")
    if (!box || Number.isNaN(chosen.getTime())) return

    const entries = [...box.querySelectorAll("[data-block-note]")]
    entries.forEach((entry) => {
      const reasons = [...entry.querySelectorAll("[data-reason]")]
      const shown = reasons.find(({ dataset }) => !dataset.from || new Date(dataset.from) <= chosen)
      reasons.forEach((reason) => {
        reason.hidden = reason !== shown
      })
      entry.hidden = !shown
    })
    box.hidden = entries.every((entry) => entry.hidden)
  },

  destroyed() {
    window.removeEventListener("x-show", this.onShow)
  }
}
