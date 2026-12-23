// The poll form as a small editor: sort rows by dragging, limit places with a
// switch, pick days in a calendar and see what invitees will see.
//
// The form works without this script: all fields are rendered by the server,
// and the controls here stay hidden.

import { addRow, refresh } from "./poll-dates"

const form = () => document.querySelector("#poll-form")
const lang = () => document.documentElement.lang || undefined
const visibleRows = root =>
  Array.from(root.querySelectorAll("[data-editor-row]")).filter(row => !row.hidden)
const pad = n => String(n).padStart(2, "0")
const iso = date => `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`

function element(tag, properties = {}, ...children) {
  const node = Object.assign(document.createElement(tag), properties)
  node.append(...children)
  return node
}

// Sorting. The dragged row stays where it is in the document and the others
// move around it, so that the handle keeps the pointer.

function move(row, step) {
  const rows = visibleRows(row.parentElement)
  const other = rows[rows.indexOf(row) + step]
  if (!other) return false
  if (step < 0) row.after(other)
  else row.before(other)
  return true
}

function initSorting(root, changed) {
  root.addEventListener("pointerdown", event => {
    const handle = event.target.closest("[data-drag]")
    if (!handle) return
    event.preventDefault()
    const row = handle.closest("[data-editor-row]")
    handle.setPointerCapture(event.pointerId)
    row.setAttribute("data-editor-dragging", "")

    const onMove = move_ => {
      const rows = visibleRows(row.parentElement)
      const index = rows.indexOf(row)
      const middle = other => {
        const box = other.getBoundingClientRect()
        return box.top + box.height / 2
      }
      if (index > 0 && move_.clientY < middle(rows[index - 1])) move(row, -1)
      else if (index < rows.length - 1 && move_.clientY > middle(rows[index + 1])) move(row, 1)
    }
    const stop = () => {
      row.removeAttribute("data-editor-dragging")
      handle.removeEventListener("pointermove", onMove)
      changed()
    }
    handle.addEventListener("pointermove", onMove)
    handle.addEventListener("lostpointercapture", stop, { once: true })
  })

  root.addEventListener("keydown", event => {
    const handle = event.target.closest("[data-drag]")
    const step = { ArrowUp: -1, ArrowDown: 1 }[event.key]
    if (!handle || !step) return
    event.preventDefault()
    // Moving the neighbour keeps the focus on the handle.
    move(handle.closest("[data-editor-row]"), step)
    changed()
  })
}

// The server keeps the order of the numbers, so number the rows as shown.
function renumber(root) {
  root.querySelectorAll("[data-editor-row]").forEach((row, index) => {
    row.querySelectorAll("[name]").forEach(input => {
      input.name = input.name.replace(/poll\[options\]\[\d+\]/, `poll[options][${index}]`)
    })
  })
}

function initChoices(root, changed) {
  const list = root.querySelector("[data-choice-rows]")
  if (!list) return

  // Two empty rows are enough; "Add option" brings more.
  visibleRows(list)
    .filter(row => !row.querySelector('input[type="hidden"]'))
    .filter(row => !row.querySelector("[data-choice-label]").value)
    .slice(2)
    .forEach(row => row.remove())

  const limit = root.querySelector("[data-limit-places]")
  const help = root.querySelector("[data-places-help]")
  const fields = () => Array.from(root.querySelectorAll("#poll-choices [data-places]"))

  const show = () => {
    root.querySelectorAll("#poll-choices [data-seats]").forEach(el => (el.hidden = !limit.checked))
    help.hidden = !limit.checked
  }

  limit.checked = fields().some(input => input.value)
  show()

  // Switched off, the fields are sent empty, which lifts the limit.
  limit.addEventListener("change", () => {
    fields().forEach(input => {
      if (limit.checked) input.value = input.dataset.before || ""
      else {
        input.dataset.before = input.value
        input.value = ""
      }
    })
    show()
    changed()
  })

  list.addEventListener("click", event => {
    const button = event.target.closest("[data-remove-row]")
    if (!button) return
    const row = button.closest("[data-choice-row]")
    if (row.querySelector('input[type="hidden"]')) {
      // A saved option: an empty text removes it when the form is saved.
      row.querySelector("[data-choice-label]").value = ""
      row.hidden = true
    } else if (visibleRows(list).length > 1) row.remove()
    else row.querySelector("[data-choice-label]").value = ""
    changed()
  })

  // New rows come from the script of the options and follow the switch.
  new MutationObserver(() => {
    show()
    list.querySelectorAll("[data-editor-js]").forEach(el => (el.hidden = false))
    changed()
  }).observe(list, { childList: true })
}

function initPlaces(root, changed) {
  root.addEventListener("click", event => {
    const button = event.target.closest("[data-step]")
    if (!button) return
    const input = button.parentElement.querySelector("[data-places]")
    const value = (Number(input.value) || 0) + Number(button.dataset.step)
    input.value = value > 0 ? Math.min(value, 10000) : ""
    changed()
  })
}

function initMaxChoices(root, changed) {
  const input = root.querySelector(`[name="poll[max_choices]"]`)
  const buttons = Array.from(root.querySelectorAll("[data-max-choices]"))
  if (!input) return
  const mark = () =>
    buttons.forEach(b => b.setAttribute("aria-pressed", String(b.dataset.maxChoices === input.value)))
  buttons.forEach(button =>
    button.addEventListener("click", () => {
      input.value = button.dataset.maxChoices
      mark()
      changed()
    })
  )
  input.addEventListener("input", mark)
  mark()
}

// The calendar of a date poll. The date rows stay the data; a day is chosen
// when a row has its date.

function initCalendar(root, changed) {
  const calendar = root.querySelector("[data-poll-calendar]")
  if (!calendar) return
  const dates = root.querySelector("[data-poll-dates]")
  const target = calendar.querySelector("[data-calendar]")
  const rows = () => visibleRows(dates.querySelector("[data-poll-rows]"))
  const field = (row, name) => row.querySelector(`[data-poll-field="${name}"]`)
  const chosen = () => rows().map(row => field(row, "date").value).filter(Boolean)
  const today = iso(new Date())
  const first = chosen().sort()[0]
  const month = first ? new Date(`${first}T12:00`) : new Date()
  month.setDate(1)
  let time = null
  let painting = null

  const setTime = row => {
    if (!time || row.dataset.answered) return
    field(row, "start").value = time.start
    field(row, "end").value = time.end
    const allDayField = field(row, "all_day")
    if (allDayField) allDayField.checked = !time.start
  }

  const update = () => {
    refresh(dates)
    draw()
    changed()
  }

  const choose = (day, on) => {
    const having = rows().filter(row => field(row, "date").value === day)
    if (on && having.length === 0) {
      const row = rows().find(r => !field(r, "date").value) || addRow(dates)
      if (!row) return
      field(row, "date").value = day
      setTime(row)
    } else if (!on) {
      having.forEach(row => row.querySelector('[data-poll-action="remove"]').click())
      if (rows().length === 0) addRow(dates)
    } else return
    update()
  }

  const draw = () => {
    const taken = new Set(chosen())
    const focused = target.contains(document.activeElement) && document.activeElement.dataset.day
    const title = new Intl.DateTimeFormat(lang(), { month: "long", year: "numeric" })
    const weekday = new Intl.DateTimeFormat(lang(), { weekday: "short" })
    const long = new Intl.DateTimeFormat(lang(), { dateStyle: "full" })
    const step = n => event => {
      month.setMonth(month.getMonth() + n)
      draw()
      if (event.detail === 0) target.querySelectorAll(".evp-month button")[n < 0 ? 0 : 1].focus()
    }
    const head = element(
      "div",
      { className: "evp-month" },
      element("button", { type: "button", textContent: "‹", ariaLabel: calendar.dataset.previous, onclick: step(-1) }),
      element("strong", { textContent: title.format(month) }),
      element("button", { type: "button", textContent: "›", ariaLabel: calendar.dataset.next, onclick: step(1) })
    )
    const grid = element("div", { className: "evp-days" })
    // 1 January 2024 was a Monday.
    for (let d = 1; d <= 7; d++)
      grid.append(element("span", { textContent: weekday.format(new Date(2024, 0, d)) }))
    for (let i = (month.getDay() + 6) % 7; i > 0; i--) grid.append(element("span"))
    const date = new Date(month)
    while (date.getMonth() === month.getMonth()) {
      const day = iso(date)
      const button = element("button", {
        type: "button",
        textContent: date.getDate(),
        ariaLabel: long.format(date),
        disabled: day < today && !taken.has(day)
      })
      button.dataset.day = day
      button.setAttribute("aria-pressed", String(taken.has(day)))
      grid.append(button)
      date.setDate(date.getDate() + 1)
    }
    target.replaceChildren(head, grid)
    if (focused) target.querySelector(`[data-day="${focused}"]`)?.focus()
  }

  // A mouse can drag across days; a finger taps them, so the page still scrolls.
  target.addEventListener("pointerdown", event => {
    const button = event.target.closest("[data-day]")
    if (!button || button.disabled || event.pointerType !== "mouse") return
    painting = button.getAttribute("aria-pressed") !== "true"
    choose(button.dataset.day, painting)
  })
  target.addEventListener("pointerover", event => {
    const button = event.target.closest("[data-day]")
    if (painting === null || !button || button.disabled || event.buttons !== 1) return
    choose(button.dataset.day, painting)
  })
  target.addEventListener("click", event => {
    const button = event.target.closest("[data-day]")
    // A click of the mouse was handled when the button went down.
    if (!button || painting !== null) return
    choose(button.dataset.day, button.getAttribute("aria-pressed") !== "true")
  })
  document.addEventListener("pointerup", () => setTimeout(() => (painting = null)))

  const times = Array.from(calendar.querySelectorAll("[data-time]"))
  times.forEach(button =>
    button.addEventListener("click", () => {
      time = { start: button.dataset.time, end: button.dataset.end || "" }
      times.forEach(b => b.setAttribute("aria-pressed", String(b === button)))
      rows().filter(row => field(row, "date").value).forEach(setTime)
      update()
    })
  )

  dates.addEventListener("change", draw)
  dates.addEventListener("click", event => event.target.closest("[data-poll-action]") && draw())
  draw()
}

// What invitees will see.

function initPreview(root) {
  const sheet = root.querySelector("[data-poll-preview]")
  const texts = JSON.parse(root.dataset.texts)

  const options = () => {
    if (texts.kind === "vote")
      return [texts.yes, texts.no, texts.abstain].map(text => ({ text }))
    if (texts.kind === "choice")
      return visibleRows(root.querySelector("[data-choice-rows]")).map(row => ({
        text: row.querySelector("[data-choice-label]").value.trim(),
        places: row.querySelector("[data-places]").value
      }))

    const day = new Intl.DateTimeFormat(lang(), { weekday: "short", day: "numeric", month: "short" })
    return visibleRows(root.querySelector("[data-poll-rows]")).flatMap(row => {
      const value = name => row.querySelector(`[data-poll-field="${name}"]`)?.value || ""
      const task = row.querySelector('[name$="[label]"]')?.value.trim()
      if (!value("date") && !task) return []
      const when = value("date") ? day.format(new Date(`${value("date")}T12:00`)) : ""
      const allDay = !value("start") || row.querySelector('[data-poll-field="all_day"]')?.checked
      const times = allDay ? "" : [value("start"), value("end")].filter(Boolean).join(" – ")
      const places = row.querySelector("[data-places]")?.value
      return [{ text: [task, when, times].filter(Boolean).join(" · "), places }]
    })
  }

  // As text only: a preview is not a place to leave the form from.
  const meeting = () => {
    const value = root.querySelector(`[name="poll[online_meeting_url]"]`)?.value.trim() || ""
    if (!/^https:\/\/[^\s/\\]/i.test(value)) return ""
    try {
      const url = new URL(value)
      if (url.username || url.password) return ""
      return `${texts.meeting} ${texts.open} (${url.hostname})`
    } catch {
      return ""
    }
  }

  // Without the switch (somebody has answered) the server says which answers
  // the poll has.
  const answers = () => {
    const box = root.querySelector('input[type="checkbox"][name="poll[allow_maybe]"]')
    const maybe = box ? box.checked : texts.allow_maybe
    return [texts.yes, ...(maybe ? [texts.maybe] : []), texts.no].join(" · ")
  }

  const render = () => {
    const single = texts.kind === "vote" || root.querySelector(`[name="poll[max_choices]"]`)?.value === "1"
    const hint = {
      date: texts.date,
      vote: texts.one,
      choice: single ? texts.one : texts.many,
      helpers: texts.helpers
    }[texts.kind]
    const list = options().filter(option => option.text)
    if (list.length === 0) list.push({ text: texts.empty })

    sheet.replaceChildren(
      element("h3", { textContent: root.querySelector(`[name="poll[title]"]`).value || texts.untitled }),
      element("p", { textContent: root.querySelector(`[name="poll[description]"]`).value }),
      ...(meeting() ? [element("p", { textContent: meeting() })] : []),
      element("p", { textContent: hint }),
      ...list.map(option => {
        const row = element("div", { className: "evp-sheet__row" })
        if (texts.kind !== "date") {
          const kind = single ? " evp-sheet__mark--one" : ""
          row.append(element("span", { className: `evp-sheet__mark${kind}` }))
        }
        row.append(element("span", { textContent: option.text }))
        const note =
          texts.kind === "date"
            ? answers()
            : option.places
              ? `${texts.places}: ${option.places}`
              : ""
        row.append(element("span", { textContent: note }))
        return row
      }),
      element("div", { className: "evp-sheet__submit", textContent: texts.submit })
    )
  }

  let queued = false
  return () => {
    if (queued) return
    queued = true
    requestAnimationFrame(() => {
      queued = false
      render()
    })
  }
}

function init(root) {
  root.querySelectorAll("[data-editor-js]").forEach(el => (el.hidden = false))
  root.querySelectorAll("template").forEach(template =>
    template.content.querySelectorAll("[data-editor-js]").forEach(el => (el.hidden = false))
  )

  const changed = initPreview(root)
  initSorting(root, changed)
  initChoices(root, changed)
  initPlaces(root, changed)
  initMaxChoices(root, changed)
  initCalendar(root, changed)

  form().addEventListener("submit", () => renumber(root))
  form().addEventListener("input", changed)
  form().addEventListener("change", changed)
  form().addEventListener("click", changed)

  const tabs = Array.from(root.querySelectorAll("[data-editor-tab]"))
  tabs.forEach(tab =>
    tab.addEventListener("click", () => {
      root.dataset.tab = tab.dataset.editorTab
      tabs.forEach(t => t.setAttribute("aria-selected", String(t === tab)))
      window.scrollTo(0, 0)
    })
  )
  changed()
}

// After the date rows were set up by their own script.
function start() {
  setTimeout(() => document.querySelectorAll("[data-poll-editor]").forEach(init))
}

if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start)
else start()
