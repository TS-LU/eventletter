// Fill-in mode of the visual email editor (ADR 0017): a form instead of a
// canvas, for phones. It lists the text, buttons and images of the email in
// order and writes the changes into the same MJML. Built as a bundle of its
// own and loaded only when the mode is opened.

import { Editor } from "@tiptap/core"
import StarterKit from "@tiptap/starter-kit"
import { applyInsertion, insertIntoMjml, removeInsertion } from "./editor/block-position.js"
import {
  addPart,
  countOther,
  decodeText,
  encodeText,
  findParts,
  isSimpleText,
  removePart,
  swapParts,
  updatePart
} from "./fill-in/mjml-parts.js"

const messages = {
  en: {
    text: "Text",
    button: "Button",
    image: "Image",
    bold: "Bold",
    italic: "Italic",
    link: "Link",
    list: "List",
    address: "Web address",
    apply: "Apply",
    removeLink: "Remove link",
    buttonLabel: "Text on the button",
    buttonAddress: "Link of the button",
    choose: "Choose image",
    change: "Change image",
    description: "Description of the image (for screen readers)",
    imageLink: "Link of the image (optional)",
    up: "Move up",
    down: "Move down",
    remove: "Remove",
    addText: "Add text",
    addButton: "Add button",
    addImage: "Add image",
    add: "Add below",
    empty: "This email has nothing to fill in yet. Add a text, a button or an image.",
    other: "Some parts of this email can only be edited in the code view.",
    codeOnly: "This text has formatting that the form cannot keep. Edit it in the code view.",
    buttonDefault: "Read more"
  },
  de: {
    text: "Text",
    button: "Knopf",
    image: "Bild",
    bold: "Fett",
    italic: "Kursiv",
    link: "Link",
    list: "Liste",
    address: "Webadresse",
    apply: "Übernehmen",
    removeLink: "Link entfernen",
    buttonLabel: "Text auf dem Knopf",
    buttonAddress: "Link des Knopfs",
    choose: "Bild auswählen",
    change: "Bild ändern",
    description: "Beschreibung des Bildes (für Screenreader)",
    imageLink: "Link des Bildes (optional)",
    up: "Nach oben",
    down: "Nach unten",
    remove: "Entfernen",
    addText: "Text hinzufügen",
    addButton: "Knopf hinzufügen",
    addImage: "Bild hinzufügen",
    add: "Darunter hinzufügen",
    empty: "In dieser E-Mail gibt es noch nichts auszufüllen. Füge einen Text, einen Knopf oder ein Bild hinzu.",
    other: "Einige Teile dieser E-Mail lassen sich nur in der Code-Ansicht bearbeiten.",
    codeOnly: "Dieser Text hat eine Formatierung, die das Formular nicht erhalten kann. Bearbeite ihn in der Code-Ansicht.",
    buttonDefault: "Mehr lesen"
  },
  fr: {
    text: "Texte",
    button: "Bouton",
    image: "Image",
    bold: "Gras",
    italic: "Italique",
    link: "Lien",
    list: "Liste",
    address: "Adresse web",
    apply: "Appliquer",
    removeLink: "Supprimer le lien",
    buttonLabel: "Texte du bouton",
    buttonAddress: "Lien du bouton",
    choose: "Choisir une image",
    change: "Changer l’image",
    description: "Description de l’image (pour les lecteurs d’écran)",
    imageLink: "Lien de l’image (facultatif)",
    up: "Monter",
    down: "Descendre",
    remove: "Supprimer",
    addText: "Ajouter un texte",
    addButton: "Ajouter un bouton",
    addImage: "Ajouter une image",
    add: "Ajouter en dessous",
    empty: "Cet e-mail n’a encore rien à remplir. Ajoute un texte, un bouton ou une image.",
    other: "Certaines parties de cet e-mail ne se modifient que dans la vue code.",
    codeOnly: "Ce texte a une mise en forme que le formulaire ne peut pas conserver. Modifie-le dans la vue code.",
    buttonDefault: "En savoir plus"
  }
}

const el = (tag, attrs = {}, ...children) => {
  const node = document.createElement(tag)
  for (const [key, value] of Object.entries(attrs)) {
    if (key === "class") node.className = value
    else if (key.startsWith("on")) node.addEventListener(key.slice(2), value)
    else if (value === true) node.setAttribute(key, "")
    else if (value !== false && value != null) node.setAttribute(key, value)
  }
  node.append(...children.flat().filter((child) => child != null))
  return node
}

const debounce = (fn, ms) => {
  let timer
  return (...args) => {
    clearTimeout(timer)
    timer = setTimeout(() => fn(...args), ms)
  }
}

// An address from the form: only web, mail and phone links, and Liquid
// placeholders, so that no "javascript:" link gets into an email
const SAFE_ADDRESS = /^(https?:|mailto:|tel:|\{\{|#|\/)/i
const cleanAddress = (value) => {
  const address = value.trim()
  if (address === "" || SAFE_ADDRESS.test(address)) return address
  return /^[a-z][a-z0-9+.-]*:/i.test(address) ? "" : `https://${address}`
}

const ICONS = {
  bold: '<path d="M7 5h6a3 3 0 010 6H7zM7 11h7a3 3 0 010 6H7z"/>',
  italic: '<path d="M14 5h-4M14 19h-4M13 5l-2 14"/>',
  link: '<path d="M10 14a4 4 0 005.7 0l3-3a4 4 0 00-5.7-5.7l-1 1M14 10a4 4 0 00-5.7 0l-3 3a4 4 0 005.7 5.7l1-1"/>',
  list: '<path d="M9 6h11M9 12h11M9 18h11M4.5 6h.01M4.5 12h.01M4.5 18h.01"/>',
  up: '<path d="M6 15l6-6 6 6"/>',
  down: '<path d="M6 9l6 6 6-6"/>',
  remove: '<path d="M5 7h14M10 7V5h4v2M7 7l1 12h8l1-12"/>'
}

const icon = (name) => {
  const wrapper = document.createElement("span")
  wrapper.innerHTML = `<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICONS[name]}</svg>`
  return wrapper.firstChild
}

export function mount(container, source, options = {}) {
  const t = messages[options.locale] ?? messages.en
  let mjml = source.value
  let lastWritten = mjml
  const editors = []
  let activeEditor = null
  // One listener for the answer of the image dialog; a new click replaces it,
  // so a dialog that is closed without a choice leaves nothing behind
  let onImage = null
  const stopImage = () => {
    if (onImage) window.removeEventListener("update-image", onImage)
    onImage = null
  }

  // Keep the submitted field current. LiveView debounces the change event.
  const flush = () => {
    lastWritten = mjml
    source.value = mjml
    source.dispatchEvent(new Event("change", { bubbles: true }))
    checkField()
  }
  // The page sends the field to the server after a pause and puts the answer
  // back. An answer for an older text must not replace a newer one, so the
  // field is checked once more after the answer has had time to arrive.
  const checkField = debounce(() => {
    if (options.isActive?.() !== false && source.value !== mjml) flush()
  }, 2500)
  const write = (next) => {
    mjml = next
    flush()
  }

  // Text goes into the text being edited, like in the other views
  const insertTarget = window.EventletterInsert?.registerInsertTarget(container, (text) => {
    if (!activeEditor) return false
    activeEditor.chain().focus().insertContent(text).run()
    return true
  })

  // A block, such as an event, goes after the section with the part that was
  // used last
  let lastPart = null
  container.addEventListener("focusin", ({ target }) => {
    const item = target.closest(".fill-in__part")
    if (item) lastPart = [...item.parentElement.children].indexOf(item)
  })
  const blockTarget = window.EventletterBlocks?.registerBlockTarget(container, (block, { atCursor, signature }) => {
    const part = atCursor && lastPart !== null ? findParts(mjml)[lastPart] : null
    const insertion = insertIntoMjml(mjml, block, part ? part.start : null, signature)
    write(applyInsertion(mjml, insertion))
    render()
    const first = findParts(mjml).findIndex(({ start }) => start >= insertion.at)
    container.querySelectorAll(".fill-in__part")[first]?.scrollIntoView({ block: "center" })
    return {
      undo() {
        const before = removeInsertion(mjml, insertion)
        if (before === null) return false
        write(before)
        render()
      }
    }
  })

  const destroyEditors = () => {
    editors.splice(0).forEach((editor) => editor.destroy())
    activeEditor = null
  }

  const iconButton = (name, label, onclick, extra = {}) =>
    el("button", { type: "button", class: "fill-in__icon", title: label, "aria-label": label, onclick, ...extra }, icon(name))

  const field = (label, input) => el("label", { class: "fill-in__field" }, el("span", {}, label), input)

  // Changes of a part are written when the user types; the list is only
  // built again when parts are added, moved or removed
  const change = (index, patch) => {
    const part = { ...findParts(mjml)[index], ...patch }
    mjml = updatePart(mjml, part)
    flush()
  }

  const textPart = (part, index) => {
    if (!isSimpleText(part.content)) {
      return [
        el("p", { class: "fill-in__note" }, t.codeOnly),
        el("p", { class: "fill-in__readonly" }, decodeText(part.content.replace(/<\/(p|li|h[1-6]|div)>|<br\s*\/?>/gi, " ")).trim())
      ]
    }
    const bar = el("div", { class: "fill-in__bar", role: "toolbar" })
    const linkRow = el("div", { class: "fill-in__link", hidden: true })
    const body = el("div", { class: "fill-in__text" })

    const editor = new Editor({
      element: body,
      content: part.content,
      extensions: [
        StarterKit.configure({
          heading: false,
          blockquote: false,
          code: false,
          codeBlock: false,
          horizontalRule: false,
          strike: false,
          underline: false,
          link: { openOnClick: false, autolink: false, protocols: ["http", "https", "mailto", "tel"] }
        })
      ],
      editorProps: { attributes: { class: "fill-in__prose", role: "textbox", "aria-multiline": "true", "aria-label": t.text } },
      onFocus: () => {
        activeEditor = editor
        insertTarget?.activate()
      },
      onUpdate: ({ editor: current }) => {
        change(index, { content: current.getHTML() })
      }
    })
    editors.push(editor)

    const marks = [
      ["bold", t.bold, () => editor.chain().focus().toggleBold().run(), "bold"],
      ["italic", t.italic, () => editor.chain().focus().toggleItalic().run(), "italic"],
      ["list", t.list, () => editor.chain().focus().toggleBulletList().run(), "bulletList"]
    ]
    const buttons = marks.map(([name, label, run, active]) => {
      const button = iconButton(name, label, run, { "aria-pressed": "false" })
      editor.on("transaction", () => button.setAttribute("aria-pressed", String(editor.isActive(active))))
      return button
    })

    const address = el("input", { type: "text", inputmode: "url", autocapitalize: "none", autocorrect: "off", spellcheck: "false", "aria-label": t.address, placeholder: t.address })
    const apply = el("button", { type: "button", class: "fill-in__small", onclick: () => {
      const href = cleanAddress(address.value)
      const chain = editor.chain().focus().extendMarkRange("link")
      if (href) chain.setLink({ href }).run()
      else chain.unsetLink().run()
      linkRow.hidden = true
    } }, t.apply)
    const unlink = el("button", { type: "button", class: "fill-in__small", onclick: () => {
      editor.chain().focus().extendMarkRange("link").unsetLink().run()
      linkRow.hidden = true
    } }, t.removeLink)
    linkRow.append(address, apply, unlink)

    const linkButton = iconButton("link", t.link, () => {
      address.value = editor.getAttributes("link").href ?? ""
      linkRow.hidden = !linkRow.hidden
      if (!linkRow.hidden) address.focus()
    }, { "aria-pressed": "false" })
    editor.on("transaction", () => linkButton.setAttribute("aria-pressed", String(editor.isActive("link"))))

    bar.append(...buttons.slice(0, 2), linkButton, buttons[2])
    return [bar, linkRow, body]
  }

  const buttonPart = (part, index) => {
    const label = el("input", { type: "text", value: decodeText(part.content), oninput: (e) => change(index, { content: encodeText(e.target.value) }) })
    const href = el("input", { type: "text", inputmode: "url", autocapitalize: "none", autocorrect: "off", spellcheck: "false", value: part.href, onchange: (e) => {
      e.target.value = cleanAddress(e.target.value)
      change(index, { href: e.target.value })
    } })
    return [field(t.buttonLabel, label), field(t.buttonAddress, href)]
  }

  const imagePart = (part, index) => {
    const preview = el("img", { class: "fill-in__image", alt: "", hidden: part.src === "", src: part.src || null })
    const pick = el("button", { type: "button", class: "fill-in__small", onclick: () => {
      stopImage()
      onImage = (e) => {
        const { src } = e.detail
        stopImage()
        if (!src) return
        preview.src = src
        preview.hidden = false
        pick.textContent = t.change
        change(index, { src })
      }
      window.addEventListener("update-image", onImage)
      document.querySelector("[data-dialog-for=image]")?.dispatchEvent(new CustomEvent("x-show", { detail: {} }))
    } }, part.src ? t.change : t.choose)
    const alt = el("input", { type: "text", value: part.alt, oninput: (e) => change(index, { alt: e.target.value }) })
    const href = el("input", { type: "text", inputmode: "url", autocapitalize: "none", autocorrect: "off", spellcheck: "false", value: part.href, onchange: (e) => {
      e.target.value = cleanAddress(e.target.value)
      change(index, { href: e.target.value })
    } })
    return [preview, pick, field(t.description, alt), field(t.imageLink, href)]
  }

  const adders = (afterIndex) =>
    el("div", { class: "fill-in__add", role: "group", "aria-label": t.add },
      ...[["text", t.addText], ["button", t.addButton], ["image", t.addImage]].map(([kind, label]) =>
        el("button", { type: "button", class: "fill-in__small", onclick: () => {
          const after = afterIndex === null ? null : findParts(mjml)[afterIndex]
          write(addPart(mjml, kind, after, kind === "button" ? t.buttonDefault : ""))
          render()
        } }, label)))

  const render = () => {
    destroyEditors()
    const parts = findParts(mjml)
    const list = el("ol", { class: "fill-in__list" })

    parts.forEach((part, index) => {
      const move = (offset) => () => {
        const other = findParts(mjml)[index + offset]
        if (!other) return
        write(swapParts(mjml, findParts(mjml)[index], other))
        render()
      }
      const head = el("div", { class: "fill-in__head" },
        el("h3", {}, t[part.kind]),
        el("div", { class: "fill-in__moves" },
          iconButton("up", t.up, move(-1), { disabled: index === 0 }),
          iconButton("down", t.down, move(1), { disabled: index === parts.length - 1 }),
          iconButton("remove", t.remove, () => {
            write(removePart(mjml, findParts(mjml)[index]))
            render()
          })))
      const body = part.kind === "text" ? textPart(part, index) : part.kind === "button" ? buttonPart(part, index) : imagePart(part, index)
      list.append(el("li", { class: "fill-in__part", "data-kind": part.kind }, head, ...body))
    })

    const other = countOther(mjml)
    container.replaceChildren(
      ...[
        other > 0 ? el("p", { class: "fill-in__note" }, t.other) : null,
        parts.length === 0 ? el("p", { class: "fill-in__note" }, t.empty) : list,
        adders(parts.length === 0 ? null : parts.length - 1)
      ].filter(Boolean)
    )
  }

  render()

  return {
    // Take over the source after it was changed in another view
    reload() {
      if (source.value === lastWritten) return
      mjml = source.value
      lastWritten = mjml
      render()
    },
    destroy() {
      blockTarget?.remove()
      stopImage()
      destroyEditors()
    }
  }
}

window.EventletterFillIn = { mount }
