// Eventletter: dates are written in the language of the page, with the region
// of the browser where both agree.
const pageLocale = () => {
  const lang = document.documentElement.lang
  if (!lang) return undefined
  const prefix = lang.toLowerCase()
  return (navigator.languages || []).find(l => l.toLowerCase().startsWith(prefix)) || lang
}

/**
 * This hook can be used on inputs with type=time.
 * Specify a UTC ISO 8601 string as data-value.
 */
export const SetLocalTimeValue = {
  mounted() {
    const rawDate = this.el.dataset.value
    if (!rawDate) return

    const date = new Date(rawDate)
    const h = date.getHours() < 10 ? "0" + date.getHours() : date.getHours()
    const m = date.getMinutes() < 10 ? "0" + date.getMinutes() : date.getMinutes()
    this.el.value = `${h}:${m}`
  }
}

/**
 * This hook can be used on inputs with type=date.
 * Specify a UTC ISO 8601 string as data-value.
 */
export const SetLocalDateValue = {
  mounted() {
    const rawDate = this.el.dataset.value
    if (!rawDate) return

    const date = new Date(rawDate)
    const y = date.getFullYear()
    const m = (date.getMonth() + 1) < 10 ? "0" + (date.getMonth() + 1) : (date.getMonth() + 1)
    const d = date.getDate() < 10 ? "0" + date.getDate() : date.getDate()
    this.el.value = `${y}-${m}-${d}`
  }
}

/**
 * This hook replaces the inner text of an element with a formatted local date.
 * Specify a UTC ISO 8601 string as data-value.
 */
const putLocalDateTime = el => {
  const rawDate = el.dataset.value
  if (!rawDate) return

  const date = new Date(rawDate)

  // Eventletter: a short form for cards ("short", or "day" without a time),
  // optionally in a given time zone. The year only when it is not this one.
  const resolution = el.dataset.resolution
  if (resolution === "short" || resolution === "day") {
    const time = resolution === "short" ? "2-digit" : undefined
    const timeZone = el.dataset.timeZone || undefined
    const year = new Intl.DateTimeFormat("en", { timeZone, year: "numeric" })
    el.innerText = date.toLocaleString(pageLocale(), {
      weekday: "short",
      day: "2-digit",
      month: "2-digit",
      year: year.format(date) === year.format(new Date()) ? undefined : "numeric",
      hour: time,
      minute: time,
      timeZone
    })
    return
  }

  el.innerText = date.toLocaleString(pageLocale(), {
    weekday: "short",
    year: "numeric",
    month: "short",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: el.dataset.resolution === "second" ? "2-digit" : undefined
  })
}
export const SetLocalDateTimeContent = {
  mounted() {
    putLocalDateTime(this.el)
  },
  updated() {
    putLocalDateTime(this.el)
  }
}

/**
 * This hook replaces the inner text of an element with a formatted local date (date only, no time).
 * Specify a date string (YYYY-MM-DD) as data-value.
 */
const putLocalDate = el => {
  const rawDate = el.dataset.value
  if (!rawDate) return

  const date = new Date(rawDate + "T00:00:00Z")
  el.innerText = date.toLocaleDateString(pageLocale(), {
    // Eventletter: a date without a time stays the same day in every zone
    timeZone: "UTC",
    year: "numeric",
    month: "long",
    day: "numeric"
  })
}
export const SetLocalDateContent = {
  mounted() {
    putLocalDate(this.el)
  },
  updated() {
    putLocalDate(this.el)
  }
}
