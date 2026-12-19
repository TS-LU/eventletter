// Button that shows or hides a password (templates/auth/login.html.heex).
//
// The button carries the id of its field in data-target and both labels in
// data-label-show and data-label-hide. Nothing is stored, and the field keeps
// its name, so the form is sent as before.

document.addEventListener("click", (event) => {
  const button = event.target.closest("[data-password-toggle]")
  if (!button) return

  const field = document.getElementById(button.dataset.target)
  if (!field) return

  const show = field.type === "password"
  field.type = show ? "text" : "password"
  button.setAttribute("aria-pressed", String(show))
  button.setAttribute("aria-label", show ? button.dataset.labelHide : button.dataset.labelShow)
  field.focus()
})
