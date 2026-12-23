// Run with: node assets/js/editor/footer.test.mjs
import assert from "node:assert"
import { keepFooterLast } from "./footer.js"

// The few parts of a GrapesJS component that the footer code uses
const component = (type, children = [], attributes = {}) => {
  const node = {
    type,
    props: {},
    models: [],
    parentNode: null,
    set(values) {
      Object.assign(node.props, values)
    },
    getAttributes: () => attributes,
    parent: () => node.parentNode,
    components: () => ({
      models: node.models,
      length: node.models.length,
      at: (index) => node.models[index],
      forEach: (fn) => node.models.forEach(fn)
    }),
    findType: (wanted) =>
      node.models.flatMap((child) => (child.type === wanted ? [child] : child.findType(wanted))),
    move(target, { at }) {
      const siblings = node.parentNode.models
      siblings.splice(siblings.indexOf(node), 1)
      target.models.splice(at, 0, node)
      node.parentNode = target
    }
  }
  children.forEach((child) => {
    child.parentNode = node
    node.models.push(child)
  })
  return node
}

const text = component("mj-text")
const column = component("mj-column", [text])
const footer = component("mj-section", [column], { "css-class": "eventletter-footer" })
const first = component("mj-section")
const body = component("mj-body", [footer, first])
const wrapper = component("wrapper", [component("mjml", [body])])

const handlers = {}
const editor = {
  getWrapper: () => wrapper,
  on: (event, fn) => (handlers[event] ||= []).push(fn)
}

const settle = keepFooterLast(editor)

// The footer is moved behind a section that stood after it
assert.deepEqual(body.models, [first, footer])

// The whole footer is locked. `stylable` has to stay a list: grapesjs-mjml
// reads it as one when it draws a column, and fails on `false`
for (const part of [footer, column, text]) {
  assert.equal(part.props.removable, false)
  assert.equal(part.props.draggable, false)
  assert.deepEqual(part.props.stylable, [])
}
assert.equal(first.props.removable, undefined)

// A section added later goes before the footer
const later = component("mj-section")
later.parentNode = body
body.models.push(later)
handlers["component:add"].forEach((fn) => fn(later))
assert.deepEqual(body.models, [first, later, footer])

settle()
assert.deepEqual(body.models, [first, later, footer])

console.log("footer: ok")
