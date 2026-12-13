// Side menu in collapsible groups (_eventletter_menu.html.heex).
//
// The groups are <details> elements and open without this script. The script
// adds what the browser does not do:
// - keeps aria-expanded of each group heading up to date,
// - in the narrow bar (640 to 1023 px, or collapsed from 1024 px) keeps one
//   panel open at a time and closes it on a tap elsewhere or with Escape,
// - the button "Collapse sidebar" from 1024 px, remembered in localStorage.

const STORAGE_KEY = "eventletter-menu-collapsed"
const RAIL = "(min-width: 640px) and (max-width: 1023.98px)"
const WIDE = "(min-width: 1024px)"

function initMenu() {
  const nav = document.querySelector("[data-evm]")
  if (!nav) return

  const root = document.documentElement
  const groups = Array.from(nav.querySelectorAll("details[data-evm-group]"))
  const collapse = nav.querySelector("[data-evm-collapse]")
  const railQuery = window.matchMedia(RAIL)
  const wideQuery = window.matchMedia(WIDE)

  const isRail = () =>
    railQuery.matches || (wideQuery.matches && root.classList.contains("evm-collapsed"))

  // A panel stays inside the window: it moves up as far as it would end below
  // the lower edge.
  const place = (group) => {
    const panel = group.querySelector(".evm-items")
    if (!panel) return
    panel.style.marginTop = ""
    if (!group.open || !isRail()) return
    const box = panel.getBoundingClientRect()
    const below = box.bottom - (window.innerHeight - 8)
    if (below > 0) panel.style.marginTop = `-${Math.min(below, box.top - 8)}px`
  }

  const sync = (group) => {
    place(group)
    const summary = group.querySelector("summary")
    if (summary) summary.setAttribute("aria-expanded", group.open ? "true" : "false")
  }

  // Panels are closed in the narrow bar; in the wide bar and the drawer the
  // group of the current page is open.
  const reset = () => {
    const rail = isRail()
    groups.forEach((group) => {
      group.open = !rail && group.dataset.evmCurrent === "true"
      sync(group)
    })
  }

  const updateCollapse = () => {
    if (!collapse) return
    const collapsed = root.classList.contains("evm-collapsed")
    const label = collapsed ? collapse.dataset.labelExpand : collapse.dataset.labelCollapse
    collapse.setAttribute("aria-pressed", collapsed ? "true" : "false")
    collapse.title = label
    const text = collapse.querySelector("[data-evm-collapse-label]")
    if (text) text.textContent = label
  }

  try {
    if (window.localStorage.getItem(STORAGE_KEY) === "1") root.classList.add("evm-collapsed")
  } catch (_error) {
    // Storage is not available, the bar stays wide.
  }

  groups.forEach((group) => {
    group.addEventListener("toggle", () => {
      sync(group)
      if (group.open && isRail()) {
        groups.forEach((other) => {
          if (other !== group) other.open = false
        })
      }
    })
  })

  document.addEventListener("click", (event) => {
    if (!isRail()) return
    groups.forEach((group) => {
      if (group.open && !group.contains(event.target)) group.open = false
    })
  })

  document.addEventListener("keydown", (event) => {
    if (event.key !== "Escape" || !isRail()) return
    const open = groups.find((group) => group.open)
    if (!open) return
    open.open = false
    const summary = open.querySelector("summary")
    if (summary) summary.focus()
  })

  if (collapse) {
    collapse.addEventListener("click", () => {
      const collapsed = root.classList.toggle("evm-collapsed")
      try {
        window.localStorage.setItem(STORAGE_KEY, collapsed ? "1" : "0")
      } catch (_error) {
        // Not remembered, the bar is still collapsed on this page.
      }
      updateCollapse()
      reset()
    })
  }

  const placeAll = () => groups.forEach(place)
  window.addEventListener("resize", placeAll)
  window.addEventListener("orientationchange", placeAll)

  railQuery.addEventListener("change", reset)
  wideQuery.addEventListener("change", reset)

  updateCollapse()
  reset()
  nav.classList.add("evm--ready")
}

// The switch of the drawer on phones: tells its state and closes with Escape.
function initDrawer() {
  const toggle = document.getElementById("main-menu-toggle")
  if (!toggle) return

  const buttons = ["show-main-menu", "hide-main-menu"].map((id) => document.getElementById(id))
  const sync = () => {
    const state = toggle.checked ? "true" : "false"
    toggle.setAttribute("aria-expanded", state)
    buttons.forEach((button) => button && button.setAttribute("aria-expanded", state))
  }

  toggle.addEventListener("change", sync)
  document.addEventListener("keydown", (event) => {
    if (event.key !== "Escape" || !toggle.checked) return
    toggle.checked = false
    sync()
    toggle.focus()
  })
  sync()
}

// The button "New" of the start page: closes with Escape and on a tap
// elsewhere.
function initNewButton() {
  const menu = document.querySelector("details[data-evm-new]")
  if (!menu) return

  document.addEventListener("click", (event) => {
    if (menu.open && !menu.contains(event.target)) menu.open = false
  })
  document.addEventListener("keydown", (event) => {
    if (event.key !== "Escape" || !menu.open) return
    menu.open = false
    menu.querySelector("summary").focus()
  })
}

function init() {
  initNewButton()
  initDrawer()
  initMenu()
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", init)
} else {
  init()
}
