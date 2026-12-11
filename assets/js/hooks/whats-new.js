// "What's new" window after an update: open the dialog rendered by the
// layout as a modal and move the focus to its title. Escape and the close
// button are handled by the browser.

function openWhatsNew() {
  const dialog = document.querySelector("dialog[data-whats-new]")
  if (!dialog || dialog.open || typeof dialog.showModal !== "function") return
  dialog.showModal()
  const title = dialog.querySelector("[data-whats-new-title]")
  if (title) title.focus()
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", openWhatsNew)
} else {
  openWhatsNew()
}
