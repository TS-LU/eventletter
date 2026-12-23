import EditorJS from "@editorjs/editorjs"
import Header from "@editorjs/header"
import List from "@editorjs/nested-list"
import Quote from "@editorjs/quote"
import DOMPurify from "dompurify"
import { insertIntoInput, registerInsertTarget } from "../../editor/insert-at-cursor.js"
import Button from "./blocks/button"
import Image from "./blocks/image"
import Layout from "./blocks/layout"
import Separator from "./blocks/separator"
import SocialIcons from "./blocks/social-icons"
import Alignment from "./tools/alignment"
import TextColor from "./tools/text-color"
import AlignmentTune from "./tunes/alignment"
import { insertEditorBlocks } from "./insert-blocks"

const sanitizeConfig = {
  ADD_ATTR: ["target"],
  FORBID_TAGS: ["style", "form", "input", "button", "textarea", "select", "option"]
}

// Sanitize all HTML strings
const sanitizeBlockData = (value) => {
  if (Array.isArray(value)) return value.map(sanitizeBlockData)

  if (value && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value).map(([key, entry]) => [key, sanitizeBlockData(entry)])
    )
  }

  if (typeof value !== "string" || !value.includes("<")) return value

  const sanitizedValue = DOMPurify.sanitize(value, sanitizeConfig)
  return DOMPurify.removed.length === 0 ? value : sanitizedValue
}

export default class BlockEditor {
  constructor(place, source) {
    const editor = new EditorJS({
      holder: place,
      placeholder: document.querySelector(".block-container-assets .editor-placeholder").innerText,
      data: sanitizeBlockData(JSON.parse(source.value)),
      logLevel: "WARN",
      tools: {
        textColor: {
          class: TextColor
        },
        alignment: {
          class: AlignmentTune
        },
        alignmentInline: {
          class: Alignment
        },
        header: {
          class: Header,
          inlineToolbar: true,
          config: {
            levels: [1, 2, 3]
          },
          tunes: ["alignment"]
        },
        paragraph: {
          tunes: ["alignment"]
        },
        layout: {
          class: Layout,
          config: {
            tools: {
              alignment: {
                class: AlignmentTune
              },
              alignmentInline: {
                class: Alignment
              },
              header: {
                class: Header,
                inlineToolbar: true,
                config: {
                  levels: [1, 2, 3]
                },
                tunes: ["alignment"]
              },
              paragraph: {
                tunes: ["alignment"]
              },
              button: Button,
              image: {
                class: Image,
                inlineToolbar: true
              },
              quote: {
                class: Quote,
                inlineToolbar: true
              },
              list: {
                class: List,
                inlineToolbar: true
              },
              socialIcons: SocialIcons,
              separator: Separator
            }
          }
        },
        button: Button,
        image: {
          class: Image,
          inlineToolbar: true
        },
        quote: {
          class: Quote,
          inlineToolbar: true
        },
        list: {
          class: List,
          inlineToolbar: true
        },
        separator: Separator,
        socialIcons: SocialIcons
      },
      onChange() {
        window.setUnsavedReminder(true)
        editor.save().then((outputData) => {
          source.value = JSON.stringify(outputData)
          source.dispatchEvent(new Event("input", { bubbles: true }))
        }).catch((error) => {
          console.warn("Error saving editor content", error)
        })
      }
    })

    place.addEventListener("focusout", () => {
      editor.save().then((outputData) => {
        const value = JSON.stringify(outputData)
        if (source.value !== value) {
          source.value = value
          source.dispatchEvent(new Event("input", { bubbles: true }))
        }
      }).catch((error) => {
        console.warn("Error saving editor content", error)
      })
    })

    // Eventletter: insert text at the cursor. The buttons can take the focus
    // when the keyboard is used, so the last selection is remembered.
    let lastRange = null
    let lastField = null
    const rememberRange = () => {
      const selection = document.getSelection()
      if (!selection.rangeCount || !place.contains(selection.anchorNode)) return
      lastRange = selection.getRangeAt(0).cloneRange()
    }
    document.addEventListener("selectionchange", rememberRange)
    place.addEventListener("focusin", (event) => {
      lastField = event.target.matches("input, textarea") ? event.target : null
    })
    registerInsertTarget(place, (text) => {
      if (lastField?.isConnected) return insertIntoInput(lastField, text)
      rememberRange()
      if (!lastRange || !place.contains(lastRange.startContainer)) return false
      const node = lastRange.startContainer
      const editable = (node instanceof Element ? node : node.parentElement).closest("[contenteditable=true]")
      if (!editable) return false
      editable.focus()
      const selection = document.getSelection()
      selection.removeAllRanges()
      selection.addRange(lastRange)
      return document.execCommand("insertText", false, text)
    })

    // NOTE: This variable keeps track of whether
    // we've manually opened or closed the toolbar.
    // This is necessary because the API doesn't expose
    // the toolbar state
    let maybeOpen = false

    place.addEventListener("mouseleave", () => {
      editor.toolbar.close()
      maybeOpen = false
    })

    place.addEventListener("mouseenter", () => {
      if (!maybeOpen) editor.toolbar.open()
      maybeOpen = true
    })

    // Eventletter: insert blocks, such as an event
    insertEditorBlocks(editor, place)
  }
}
