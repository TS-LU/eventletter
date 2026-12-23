// Visual MJML editor (ADR 0017), built as a bundle of its own and loaded only
// in the campaign editor. It reads and writes the MJML of the campaign; the
// campaign stays of type MJML.

import grapesjs from "grapesjs"
import grapesjsMjml from "grapesjs-mjml"
import grapesjsMjmlDe from "grapesjs-mjml/locale/de.js"
import grapesjsMjmlFr from "grapesjs-mjml/locale/fr.js"
import grapesjsDe from "grapesjs/locale/de.mjs"
import grapesjsFr from "grapesjs/locale/fr.mjs"
import mjml2html from "mjml-browser"
import "grapesjs/dist/css/grapes.min.css"
import { wordsOf } from "./editor/block-position.js"
import { isFooter, keepFooterLast } from "./editor/footer.js"

const messages = {
  de: { ...grapesjsDe, ...grapesjsMjmlDe },
  fr: { ...grapesjsFr, ...grapesjsMjmlFr }
}

// Blocks without images or links of third parties. Club blocks follow.
const blocks = [
  "mj-1-column",
  "mj-2-columns",
  "mj-3-columns",
  "mj-text",
  "mj-button",
  "mj-image",
  "mj-divider",
  "mj-spacer"
]

// Club blocks: text, button, event box and signature in the colours, fonts
// and logo of the theme of the project (ADR 0004). The values are written into
// each block, so a campaign keeps its look when the theme changes later.
const clubTexts = {
  en: {
    category: "Club",
    heading: "Heading",
    headingText: "Heading",
    text: "Text",
    textText: "Write your text here.",
    button: "Button",
    buttonText: "Sign up",
    logo: "Logo",
    event: "Event box",
    eventName: "Name of the event",
    eventDate: "Date and time",
    eventPlace: "Place",
    signature: "Signature",
    signatureText: "Best regards"
  },
  de: {
    category: "Verein",
    heading: "Überschrift",
    headingText: "Überschrift",
    text: "Text",
    textText: "Schreib hier deinen Text.",
    button: "Knopf",
    buttonText: "Anmelden",
    logo: "Logo",
    event: "Veranstaltung",
    eventName: "Name der Veranstaltung",
    eventDate: "Datum und Uhrzeit",
    eventPlace: "Ort",
    signature: "Unterschrift",
    signatureText: "Beste Grüße"
  },
  fr: {
    category: "Association",
    heading: "Titre",
    headingText: "Titre",
    text: "Texte",
    textText: "Écris ici ton texte.",
    button: "Bouton",
    buttonText: "S’inscrire",
    logo: "Logo",
    event: "Encadré d’événement",
    eventName: "Nom de l’événement",
    eventDate: "Date et heure",
    eventPlace: "Lieu",
    signature: "Signature",
    signatureText: "Cordialement"
  }
}

const escapeAttr = (text) =>
  String(text ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c])

export const clubBlocks = (club = {}, locale = "en") => {
  const t = clubTexts[locale] || clubTexts.en
  const accent = escapeAttr(club.accent || "#10b981")
  const accentDark = escapeAttr(club.accent_dark || "#047857")
  const accentText = escapeAttr(club.accent_text || "#ffffff")
  const headingFont = escapeAttr(club.heading_font || "Helvetica, Arial, sans-serif")
  const bodyFont = escapeAttr(club.body_font || "Helvetica, Arial, sans-serif")
  const heading = `font-family="${headingFont}" color="${accentDark}" font-weight="bold"`
  const button = `href="" background-color="${accent}" color="${accentText}" font-family="${bodyFont}"`

  const list = [
    ["club-heading", t.heading, `<mj-text ${heading} font-size="24px">${escapeHtml(t.headingText)}</mj-text>`],
    ["club-text", t.text, `<mj-text font-family="${bodyFont}">${escapeHtml(t.textText)}</mj-text>`],
    ["club-button", t.button, `<mj-button ${button}>${escapeHtml(t.buttonText)}</mj-button>`],
    [
      "club-event",
      t.event,
      `<mj-section background-color="#f4f4f5" padding="16px"><mj-column>` +
        `<mj-text ${heading} font-size="20px">${escapeHtml(t.eventName)}</mj-text>` +
        `<mj-text font-family="${bodyFont}">${escapeHtml(t.eventDate)}<br/>${escapeHtml(t.eventPlace)}</mj-text>` +
        `<mj-button ${button}>${escapeHtml(t.buttonText)}</mj-button></mj-column></mj-section>`
    ],
    [
      "club-signature",
      t.signature,
      `<mj-text font-family="${bodyFont}">${escapeHtml(t.signatureText)}<br/>${escapeHtml(club.name || "")}</mj-text>`
    ]
  ]
  if (club.logo) {
    list.unshift([
      "club-logo",
      t.logo,
      `<mj-image src="${escapeAttr(club.logo)}" alt="${escapeAttr(club.name)}" width="120px" align="left" />`
    ])
  }
  return list.map(([id, label, content]) => ({ id, label, content, category: t.category }))
}

// A grey box instead of a placeholder image from a third party
const imagePlaceholderSrc =
  "data:image/svg+xml;charset=utf-8," +
  encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" width="600" height="300"><rect width="100%" height="100%" fill="#d4d4d8"/></svg>'
  )

// MJML adds links to web fonts of a third party for some font names. The
// preview loads no fonts from outside.
const webFonts = /<link[^>]*fonts\.googleapis\.com[^>]*>|@import url\([^)]*fonts\.googleapis\.com[^)]*\);?/g

const mjmlParser = (input, options = {}) => {
  const result = mjml2html(input, { ...options, fonts: {} })
  return { ...result, html: result.html.replace(webFonts, "") }
}

// Icons of the panel buttons as SVG, because the icon font of GrapesJS would
// be loaded from a third party
const svg = (paths) =>
  '<svg class="visual-editor-icon" viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' +
  paths +
  "</svg>"

const icons = {
  "fa-square-o": svg('<rect x="4" y="4" width="16" height="16" rx="1" stroke-dasharray="3 3"/>'),
  "fa-eye": svg('<path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>'),
  "fa-arrows-alt": svg('<path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"/>'),
  "fa-code": svg('<path d="M8 8l-4 4 4 4M16 8l4 4-4 4"/>'),
  "fa-paint-brush": svg('<path d="M18 3l3 3-9 9-3-3 9-9z"/><path d="M9 12c-3 0-5 2-5 5v3h3c3 0 5-2 5-5"/>'),
  "fa-cog": svg('<circle cx="12" cy="12" r="3"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M5 19l2-2M17 7l2-2"/>'),
  "fa-bars": svg('<path d="M4 6h16M4 12h16M4 18h16"/>'),
  "fa-th-large": svg('<rect x="4" y="4" width="7" height="7"/><rect x="13" y="4" width="7" height="7"/><rect x="4" y="13" width="7" height="7"/><rect x="13" y="13" width="7" height="7"/>')
}

const codeCommands = ["export-template", "mjml-import"]

const setUpPanels = (editor, allowCode) => {
  editor.Panels.getPanels().forEach((panel) => {
    const buttons = panel.get("buttons")
    buttons.toArray().forEach((button) => {
      const command = button.get("command")
      if (!allowCode && (codeCommands.includes(command) || codeCommands.includes(button.id))) {
        buttons.remove(button)
        return
      }
      const classes = (button.get("className") || "").split(/\s+/)
      const icon = classes.find((name) => icons[name])
      if (icon) {
        button.set("className", classes.filter((name) => name !== "fa" && !icons[name]).join(" "))
        button.set("label", icons[icon])
      }
    })
  })

  // Start with the blocks, so that new parts can be dragged in right away
  editor.Panels.getButton("views", "open-blocks")?.set("active", true)
}

const escapeHtml = (text) =>
  text.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c])

// Insert a section, such as an event, after the one with the selected part, or
// at the end. It comes before the footer and before the signature of the
// project, whose section is divided for it.
const insertSection = (editor, content, { atCursor, signature }) => {
  const body = editor.getWrapper()?.findType("mj-body")?.[0]
  if (!body) return false
  const sections = body.components()
  const footer = sections.models.find(isFooter)
  const end = footer ? sections.indexOf(footer) : sections.length

  let selected = atCursor ? editor.getEditing() || editor.getSelected() : null
  while (selected && selected.parent() !== body) selected = selected.parent()
  const at = selected && selected !== footer ? sections.indexOf(selected) + 1 : end

  const previous = at > 0 ? sections.at(at - 1) : null
  const columns = previous?.is("mj-section") ? previous.findType("mj-column") : []
  const parts = columns.length === 1 ? columns[0].components() : null
  const last = parts?.length > 1 ? parts.at(parts.length - 1) : null
  const signed = signature?.trim() && last?.is("mj-text") && wordsOf(last.getInnerHTML()) === wordsOf(signature)

  editor.select()
  const [section] = body.append(content, { at })
  if (signed) {
    const [rest] = body.append("<mj-section><mj-column></mj-column></mj-section>", { at: at + 1 })
    rest.addAttributes(previous.getAttributes({ noClass: true, noStyle: true }))
    const [column] = rest.findType("mj-column")
    column.addAttributes(columns[0].getAttributes({ noClass: true, noStyle: true }))
    last.move(column, { at: 0 })
  }
  editor.select(section)
  editor.Canvas.scrollTo(section, { behavior: "smooth", block: "center" })
  return {}
}

export function mount(container, source, options = {}) {
  const locale = messages[options.locale] ? options.locale : "en"

  const editor = grapesjs.init({
    container,
    height: "100%",
    fromElement: false,
    storageManager: false,
    // GrapesJS reports its use to its vendor unless this is off
    telemetry: false,
    cssIcons: "",
    i18n: { locale, detectLocale: false, localeFallback: "en", messages },
    assetManager: { upload: false },
    parser: {
      optionsHtml: { allowScripts: false, allowUnsafeAttr: false, allowUnsafeAttrValue: false }
    },
    plugins: [grapesjsMjml],
    pluginsOpts: {
      [grapesjsMjml]: { blocks, imagePlaceholderSrc, mjmlParser, fonts: {} }
    },
    components: source.value
  })

  clubBlocks(options.club, locale).forEach(({ id, ...block }) => editor.Blocks.add(id, block))

  setUpPanels(editor, options.code === true)
  const settleFooter = keepFooterLast(editor)

  // The canvas runs no script from the content of a campaign and loads no
  // styles or fonts from other hosts, also not the web fonts that MJML links
  // for some font names. Images may come from anywhere.
  const protectFrame = ({ window: frameWindow }) => {
    const doc = frameWindow?.document
    if (!doc || doc.querySelector("meta[data-eventletter-csp]")) return
    const meta = doc.createElement("meta")
    meta.httpEquiv = "Content-Security-Policy"
    meta.content =
      "default-src 'none'; script-src 'none'; style-src 'self' 'unsafe-inline'; font-src 'self' data:; img-src * data: blob:"
    meta.dataset.eventletterCsp = ""
    doc.head.prepend(meta)
  }
  editor.on("canvas:frame:load", protectFrame)
  const frameWindow = editor.Canvas.getWindow()
  if (frameWindow) protectFrame({ window: frameWindow })

  // Write the MJML back into the form field of the campaign
  let lastValue = source.value
  const save = () => {
    const value = editor.getHtml()
    if (value === lastValue) return
    lastValue = value
    source.value = value
    source.dispatchEvent(new Event("change", { bubbles: true }))
  }
  editor.on("update", save)

  // Insert text at the cursor of the text being edited
  const insertTarget = window.EventletterInsert?.registerInsertTarget(container, (text) => {
    const rte = editor.RichTextEditor.globalRte
    if (!editor.getEditing() || !rte) return false
    rte.insertHTML(escapeHtml(text))
    // The editor selects what it inserted; the next letter would replace it
    rte.selection()?.collapseToEnd()
    return true
  })
  editor.on("rte:enable", () => insertTarget?.activate())

  const blockTarget = window.EventletterBlocks?.registerBlockTarget(container, (block, place) => {
    const result = insertSection(editor, block.content, place)
    save()
    return result
  })
  editor.on("rte:enable component:selected", () => blockTarget?.activate())

  return {
    editor,
    // Take over the source after it was changed in the code view
    reload() {
      if (source.value === lastValue) return
      lastValue = source.value
      editor.setComponents(source.value)
      settleFooter()
    },
    destroy() {
      blockTarget?.remove()
      editor.destroy()
    }
  }
}

window.EventletterVisualEditor = { mount }
