// The footer with the unsubscribe link: it stays in the email, at the end,
// and is not edited in the canvas

export const FOOTER_CLASS = "eventletter-footer"

const LOCKED = {
  removable: false,
  draggable: false,
  copyable: false,
  editable: false,
  droppable: false,
  highlightable: true
}

export const isFooter = (component) =>
  (component.getAttributes?.()["css-class"] || "").split(/\s+/).includes(FOOTER_CLASS)

const lockTree = (component) => {
  // No property can be styled. This has to be an empty list and not `false`:
  // grapesjs-mjml reads it as a list of CSS properties when it draws a column.
  component.set({ ...LOCKED, stylable: [] })
  component.components().forEach(lockTree)
}

const inFooter = (component) => {
  for (let c = component; c; c = c.parent?.()) if (isFooter(c)) return true
  return false
}

export const keepFooterLast = (editor) => {
  let moving = false
  const settle = () => {
    if (moving) return
    // By component type: `find` takes a CSS selector for the canvas, where
    // no element is called mj-body
    const body = editor.getWrapper()?.findType("mj-body")?.[0]
    if (!body) return
    const children = body.components()
    const footer = children.models.find(isFooter)
    if (!footer) return
    lockTree(footer)
    if (children.at(children.length - 1) === footer) return
    moving = true
    footer.move(body, { at: children.length })
    moving = false
  }
  // Parts of the footer that exist later (text inside, the link) are locked as they appear
  const lockLate = (component) => {
    if (inFooter(component)) lockTree(component)
  }
  editor.on("component:add", lockLate)
  editor.on("component:mount", lockLate)
  editor.on("component:selected", lockLate)
  editor.on("component:add", settle)
  editor.on("load", settle)
  settle()
  return settle
}
