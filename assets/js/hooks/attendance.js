// Attendance list of an event: search by name and "still to record".
// Saving an entry loads the page again, so both are kept for this tab
// (sessionStorage, per event). Names are never part of an address.

function setup(root) {
  const search = root.querySelector("[data-attendance-search]")
  if (!search) return

  const key = `attendance:${root.dataset.attendance}`
  const open = root.querySelector("[data-attendance-open]")
  const rows = root.querySelectorAll("[data-name]")
  const [clear, ...others] = root.querySelectorAll("[data-attendance-clear]")
  const none = root.querySelector("[data-attendance-none]")
  const done = root.querySelector("[data-attendance-done]")
  const pressed = () => open?.getAttribute("aria-pressed") === "true"
  const show = (element, visible) => (element.style.display = visible ? "" : "none")

  function apply() {
    const query = search.value.trim().toLowerCase()
    const openOnly = pressed()
    let shown = 0

    rows.forEach(row => {
      const match =
        (!openOnly || row.dataset.open === "true") && row.dataset.name.includes(query)
      show(row, match)
      if (match) shown += 1
    })

    show(clear, search.value !== "")
    show(none, query !== "" && shown === 0)
    show(done, openOnly && shown === 0)
    open?.classList.toggle("button--cta", openOnly)

    try {
      if (search.value === "" && !openOnly) sessionStorage.removeItem(key)
      else sessionStorage.setItem(key, JSON.stringify({query: search.value, openOnly}))
    } catch (_error) {
      // Without storage the search starts empty after saving.
    }
  }

  // Searching and "still to record" replace each other, so that the message
  // about a name that is not on the list is always right.
  search.addEventListener("input", () => {
    open?.setAttribute("aria-pressed", "false")
    apply()
  })
  open?.addEventListener("click", () => {
    open.setAttribute("aria-pressed", String(!pressed()))
    search.value = ""
    apply()
  })
  ;[clear, ...others].forEach(button =>
    button.addEventListener("click", () => {
      search.value = ""
      apply()
      search.focus()
    })
  )
  // The next person is nearly always another one.
  search.addEventListener("focus", () => setTimeout(() => search.select(), 0))

  try {
    const stored = JSON.parse(sessionStorage.getItem(key)) || {}
    search.value = stored.query || ""
    if (stored.openOnly) open?.setAttribute("aria-pressed", "true")
  } catch (_error) {
    // Nothing stored or no storage.
  }

  if (open) show(open, true)
  apply()
}

document.querySelectorAll("[data-attendance]").forEach(setup)
