// Copies the link of a page without other scripts. The button appears only
// with this script; without it the field can be selected and copied by hand.

document.querySelectorAll("[data-copy-link]").forEach((root) => {
  const field = root.querySelector("input")
  const button = root.querySelector("button")
  const status = root.querySelector("[role=status]")

  field.addEventListener("focus", () => field.select())
  if (!navigator.clipboard) return

  root.querySelector("[data-copy-button]").hidden = false
  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(field.value)
      status.textContent = root.dataset.copied
    } catch {
      // Not allowed by the browser: the link is selected to be copied by hand
      field.focus()
    }
  })
})
