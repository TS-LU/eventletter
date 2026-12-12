import { defaultMarkdownSerializer } from "prosemirror-markdown"

const markdownSerializer = defaultMarkdownSerializer
markdownSerializer.marks.liquid = { open: "", close: "", mixable: false, escape: false }

markdownSerializer.nodes.image = (state, node) => {
  state.write(
    // Eventletter: backslashes are escaped too, so that one in the address or
    // title cannot undo the escaping of the character after it
    "![" + state.esc(node.attrs.alt || "") + "](" + node.attrs.src.replace(/[\\()]/g, "\\$&")
      + (node.attrs.title ? " \"" + node.attrs.title.replace(/[\\"]/g, "\\$&") + "\"" : "") + ")"
  )
  if (node.attrs.width) {
    state.write("{: width=" + node.attrs.width + "}")
  }
}

export { markdownSerializer }
