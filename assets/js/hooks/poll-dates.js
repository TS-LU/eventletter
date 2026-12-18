// Date rows of the date poll form (ADR 0011, step 3): add, copy and remove
// rows, use one time for all rows, a series helper, the weekday next to each
// date and warnings for duplicate dates and dates in the past.
//
// The form works without this script: the server renders a few empty rows,
// and the controls below stay hidden.

const INDEX_PATTERN = /poll\[options\]\[(\d+)\]/

function field(row, name) {
  return row.querySelector(`[data-poll-field="${name}"]`)
}

function rows(root) {
  return Array.from(root.querySelectorAll("[data-poll-rows] > [data-poll-row]")).filter(
    row => !row.hidden
  )
}

function isEmpty(row) {
  return !field(row, "date").value &&
    !row.querySelector('input[type="hidden"]') &&
    !row.querySelector('[name$="[label]"]')?.value.trim() &&
    !row.querySelector("[data-places]")?.value &&
    !field(row, "start").value && !field(row, "end").value
}

function nextIndex(root) {
  let max = -1
  root.querySelectorAll("[data-poll-rows] [name]").forEach(input => {
    const match = input.name.match(INDEX_PATTERN)
    if (match) max = Math.max(max, Number(match[1]))
  })
  return max + 1
}

function newRow(root) {
  const template = root.querySelector("template[data-poll-row-template]")
  const index = nextIndex(root)
  const row = template.content.firstElementChild.cloneNode(true)
  row.querySelectorAll("[name]").forEach(input => {
    input.name = input.name.replace("__INDEX__", index)
  })
  row.querySelectorAll("[data-poll-js]").forEach(el => (el.hidden = false))
  return row
}

function parseDate(value) {
  const [y, m, d] = value.split("-").map(Number)
  return new Date(y, m - 1, d)
}

function isoDate(date) {
  const pad = n => String(n).padStart(2, "0")
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`
}

// Two tasks may share a time, so in a helper list the task is part of the key.
function rowKey(row) {
  const date = field(row, "date").value
  const task = row.querySelector('[name$="[label]"]')
  return date && `${date} ${field(row, "start").value} ${task ? task.value.trim() : ""}`
}

export function refresh(root) {
  const lang = document.documentElement.lang || undefined
  const weekday = new Intl.DateTimeFormat(lang, { weekday: "long" })
  const today = isoDate(new Date())
  const seen = new Map()
  const all = rows(root)

  all.forEach(row => {
    const key = rowKey(row)
    if (key) seen.set(key, (seen.get(key) || 0) + 1)
  })

  all.forEach(row => {
    const date = field(row, "date").value
    const label = row.querySelector("[data-poll-weekday]")
    const warning = row.querySelector("[data-poll-warning]")
    label.textContent = date ? `(${weekday.format(parseDate(date))})` : ""

    const key = rowKey(row)
    if (key && seen.get(key) > 1) warning.textContent = root.dataset.warnDuplicate
    else if (date && date < today) warning.textContent = root.dataset.warnPast
    else warning.textContent = ""
  })

  const full = all.length >= Number(root.dataset.max)
  root
    .querySelectorAll('[data-poll-action="add"], [data-poll-action="copy"], [data-poll-action="series"]')
    .forEach(button => (button.disabled = full))
}

export function addRow(root, after) {
  if (rows(root).length >= Number(root.dataset.max)) return null
  const row = newRow(root)
  if (after) after.after(row)
  else root.querySelector("[data-poll-rows]").append(row)
  return row
}

function setTime(row, source) {
  ;["start", "end"].forEach(name => (field(row, name).value = field(source, name).value))
  field(row, "all_day").checked = field(source, "all_day").checked
}

function addSeries(root) {
  const value = name => root.querySelector(`[data-series="${name}"]`).value
  if (!value("from")) return
  const isoDay = Number(value("weekday"))
  const count = Math.max(1, Number(value("count")) || 1)
  const date = parseDate(value("from"))
  // JavaScript counts Sunday as 0, ISO as 7.
  while (((date.getDay() + 6) % 7) + 1 !== isoDay) date.setDate(date.getDate() + 1)

  for (let i = 0; i < count; i++) {
    const row = rows(root).find(isEmpty) || addRow(root)
    if (!row) break
    field(row, "date").value = isoDate(date)
    field(row, "start").value = value("start")
    field(row, "all_day").checked = !value("start")
    date.setDate(date.getDate() + 7)
  }
}

function renumber(root) {
  root.querySelectorAll("[data-poll-rows] > [data-poll-row]").forEach((row, index) => {
    row.querySelectorAll("[name]").forEach(input => {
      input.name = input.name.replace(INDEX_PATTERN, `poll[options][${index}]`)
    })
  })
}

function init(root) {
  root.querySelectorAll("[data-poll-js]").forEach(el => (el.hidden = false))

  // Keep one empty row; "Add date" brings more.
  rows(root)
    .filter(isEmpty)
    .slice(1)
    .forEach(row => row.remove())

  root.addEventListener("click", event => {
    const button = event.target.closest("[data-poll-action]")
    if (!button) return
    const row = button.closest("[data-poll-row]")

    switch (button.dataset.pollAction) {
      case "add": {
        const added = addRow(root)
        if (added) field(added, "date").focus()
        break
      }
      case "copy": {
        const copy = addRow(root, row)
        if (copy) {
          field(copy, "date").value = field(row, "date").value
          setTime(copy, row)
          field(copy, "date").focus()
        }
        break
      }
      case "time-for-all":
        rows(root).forEach(other => other !== row && !other.dataset.answered && setTime(other, row))
        break
      case "remove":
        if (row.querySelector('input[type="hidden"]')) {
          // A saved date: an empty day removes it when the form is saved.
          field(row, "date").value = ""
          row.hidden = true
        } else {
          row.remove()
        }
        break
      case "series":
        addSeries(root)
        break
    }
    refresh(root)
  })

  // Rows can be inserted between others ("Copy row"), so number them in the
  // order they are shown before the form is sent. The server keeps that order.
  const form = root.closest("form")
  if (form) form.addEventListener("submit", () => renumber(root))

  root.addEventListener("input", () => refresh(root))
  root.addEventListener("change", () => refresh(root))
  refresh(root)
}

function start() {
  document.querySelectorAll("[data-poll-dates]").forEach(init)
}

if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start)
else start()
