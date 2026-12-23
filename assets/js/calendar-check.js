// While a calendar is compared, the button says so and takes no second click
// (ADR 0038). Without this script the comparison works the same.

document.querySelectorAll("[data-calendar-compare]").forEach((button) => {
  const label = button.textContent
  let busy = false

  button.form.addEventListener("submit", (event) => {
    if (event.submitter !== button) return
    if (busy) return event.preventDefault()

    busy = true
    button.textContent = button.dataset.calendarCompare
    button.setAttribute("aria-disabled", "true")
  })

  // The page can come back from the cache of the browser
  window.addEventListener("pageshow", () => {
    busy = false
    button.textContent = label
    button.removeAttribute("aria-disabled")
  })
})
