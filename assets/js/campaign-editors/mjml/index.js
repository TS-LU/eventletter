import { defaultKeymap } from "@codemirror/commands"
import { html } from "@codemirror/lang-html"
import { EditorState } from "@codemirror/state"
import { EditorView, keymap } from "@codemirror/view"
import { basicSetup } from "codemirror"

import { registerInsertTarget } from "../../editor/insert-at-cursor.js"
import { indentAndAutocompleteWithTab, saveUpdates } from "./helpers.js"
import { keilaContentHighlight } from "./keila_content_highlight.js"
import tags from "./tags.js"
import theme from "./theme.js"

export default class MjmlEditor {
  static activeEditor = null

  constructor(place, source, options = {}) {
    this.source = source
    this.place = place
    const extraTags = options.extraTags ?? tags

    let state = EditorState.create({
      doc: source.value,
      extensions: [
        basicSetup,
        html({ extraTags, selfClosingTags: true }),
        keymap.of([...defaultKeymap, indentAndAutocompleteWithTab]),
        theme,
        keilaContentHighlight,
        saveUpdates(source)
      ]
    })

    this.view = new EditorView({
      state: state,
      parent: place
    })

    // Eventletter: insert text at the cursor, and take over the source after
    // the visual editor changed it
    registerInsertTarget(this.view.dom, (text) => {
      this.view.dispatch(this.view.state.replaceSelection(text))
      this.view.focus()
      return true
    })
    source.addEventListener("eventletter:reload", () => {
      const doc = this.view.state.doc.toString()
      if (doc === source.value) return
      this.view.dispatch({ changes: { from: 0, to: doc.length, insert: source.value } })
    })

    if (!MjmlEditor.activeEditor?.view.dom.isConnected) MjmlEditor.activeEditor = this
    this.view.dom.addEventListener("focusin", () => {
      MjmlEditor.activeEditor = this
    })

    const toolbar = options.toolbar
    toolbar.addEventListener("x-show-image-dialog", () => {
      if (MjmlEditor.activeEditor !== this) return
      document
        .querySelector("[data-dialog-for=image]")
        .dispatchEvent(new CustomEvent("x-show", { detail: {} }))
      window.addEventListener(
        "update-image",
        (e) => {
          const { src } = e.detail
          if (!src) {
            this.view.focus()
            return
          }
          this.view.dispatch(this.view.state.replaceSelection(src))
        },
        { once: true }
      )
    })
  }
}
