// Light and dark interface (components/appearance.ex).
//
// A small script in the head of the layout sets data-theme on <html> before the
// first paint. This file keeps it up to date: when the person picks another
// choice, when the device changes its setting, or another tab changes it.

const STORAGE_KEY = "eventletter-theme"
const LIGHT = "(prefers-color-scheme: light)"

function initTheme() {
  const root = document.documentElement
  // Only the layout of the interface sets the attribute.
  if (!root.dataset.theme) return

  const query = window.matchMedia(LIGHT)

  const stored = () => {
    try {
      const value = window.localStorage.getItem(STORAGE_KEY)
      return value === "light" || value === "dark" ? value : "auto"
    } catch (_error) {
      return "auto"
    }
  }

  let choice = stored()

  const apply = () => {
    const theme = choice === "auto" ? (query.matches ? "light" : "dark") : choice
    const changed = root.dataset.theme !== theme
    root.dataset.theme = theme
    document.querySelectorAll("[data-theme-choice]").forEach((input) => {
      input.checked = input.value === choice
    })
    if (changed) window.dispatchEvent(new CustomEvent("eventletter:theme"))
  }

  document.addEventListener("change", (event) => {
    if (!event.target.matches("[data-theme-choice]")) return
    choice = event.target.value
    try {
      window.localStorage.setItem(STORAGE_KEY, choice)
    } catch (_error) {
      // Not remembered, the choice still applies to this page.
    }
    apply()
  })

  query.addEventListener("change", apply)
  window.addEventListener("storage", (event) => {
    if (event.key !== STORAGE_KEY) return
    choice = stored()
    apply()
  })
  // LiveView renders parts of a page again.
  window.addEventListener("phx:page-loading-stop", apply)

  apply()
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", initTheme)
} else {
  initTheme()
}
