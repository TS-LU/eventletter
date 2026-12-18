// Options of a choice (ADR 0029): add rows with the button or with Enter.
// The form works without this script, the server renders a few empty rows.

function setup(root) {
  const rows = root.querySelector("[data-choice-rows]")
  const template = root.querySelector("template[data-choice-template]")
  const button = root.querySelector("[data-choice-add]")
  const max = Number(root.dataset.max)
  let next = rows.children.length

  function add() {
    if (Array.from(rows.children).filter(row => !row.hidden).length >= max) return
    const row = template.content.firstElementChild.cloneNode(true)
    row.querySelectorAll("[name]").forEach(input => {
      input.name = input.name.replace("__INDEX__", next)
    })
    next += 1
    rows.appendChild(row)
    row.querySelector("[data-choice-label]").focus()
  }

  button.hidden = false
  button.addEventListener("click", add)
  root.addEventListener("keydown", event => {
    if (event.key !== "Enter" || !event.target.matches("[data-choice-label]")) return
    event.preventDefault()
    const row = event.target.closest("[data-choice-row]")
    let following = row.nextElementSibling
    while (following?.hidden) following = following.nextElementSibling
    if (following) following.querySelector("[data-choice-label]").focus()
    else add()
  })
}

document.querySelectorAll("[data-poll-choices]").forEach(setup)
