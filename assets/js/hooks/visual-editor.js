// Eventletter: loads the visual MJML editor (ADR 0017) only when a visual
// campaign is opened, and switches between the visual view, the fill-in view
// (a form, the default on phones) and the code view.

const WIDE = "(min-width: 640px)"

const loading = {}

const loadScript = (key, src, styleHref) => {
  if (window[key]) return Promise.resolve(window[key])
  if (loading[key]) return loading[key]

  loading[key] = new Promise((resolve, reject) => {
    if (styleHref) {
      const style = document.createElement("link")
      style.rel = "stylesheet"
      style.href = styleHref
      document.head.appendChild(style)
    }

    const script = document.createElement("script")
    script.src = src
    script.onload = () => resolve(window[key])
    script.onerror = () => {
      loading[key] = null
      reject(new Error("The editor could not be loaded"))
    }
    document.head.appendChild(script)
  })
  return loading[key]
}

export const VisualMjmlEditor = {
  mounted() {
    this.source = document.querySelector(this.el.dataset.target)
    this.canvas = this.el.querySelector("[data-visual-canvas]")
    this.fill = this.el.querySelector("[data-fill-in]")
    this.instance = null
    this.fillInstance = null

    this.media = window.matchMedia(WIDE)
    this.onMedia = () => {
      if (!this.media.matches && this.view === "visual") this.show("fill")
    }
    this.media.addEventListener("change", this.onMedia)

    this.el.querySelectorAll("[data-editor-view]").forEach((button) => {
      button.addEventListener("click", () => this.show(button.dataset.editorView))
    })

    // Phones start with the form, larger screens with the canvas
    this.setView(this.media.matches ? "visual" : "fill")
    this.mountView(this.view)
  },

  mountVisual() {
    if (this.instance || this.mountingVisual || !this.media.matches) return
    this.mountingVisual = true
    loadScript("EventletterVisualEditor", this.el.dataset.script, this.el.dataset.style)
      .then((visualEditor) => {
        if (!this.el.isConnected) return
        // GrapesJS sets the height of its container to 100%, so it gets a
        // container of its own inside the box with the fixed height
        const container = document.createElement("div")
        container.className = "visual-editor__mount"
        this.canvas.replaceChildren(container)
        this.instance = visualEditor.mount(container, this.source, {
          locale: this.el.dataset.locale,
          code: this.el.dataset.code === "true",
          club: JSON.parse(this.el.dataset.club || "{}")
        })
      })
      .catch(() => {
        this.fallback("visual")
      })
      .finally(() => {
        this.mountingVisual = false
      })
  },

  mountFill() {
    if (this.fillInstance) {
      this.fillInstance.reload()
      return
    }
    if (this.mountingFill) return
    this.mountingFill = true
    loadScript("EventletterFillIn", this.el.dataset.fillScript)
      .then((fillIn) => {
        if (!this.el.isConnected) return
        this.fillInstance = fillIn.mount(this.fill, this.source, {
          locale: this.el.dataset.locale,
          isActive: () => this.view === "fill"
        })
      })
      .catch(() => {
        this.fallback("fill")
      })
      .finally(() => {
        this.mountingFill = false
      })
  },

  fallback(view) {
    if (!this.el.isConnected || this.view !== view) return
    this.el.dataset.failed = "true"
    if (this.el.dataset.code === "true") this.show("code")
  },

  // LiveView resets attributes of this element when the page is rendered
  // again, so the chosen view is put back
  updated() {
    if (this.view) this.setView(this.view)
  },

  setView(view) {
    this.view = view
    this.el.dataset.view = view
    this.el.querySelectorAll("[data-editor-view]").forEach((button) => {
      button.setAttribute("aria-pressed", String(button.dataset.editorView === view))
    })
  },

  mountView(view) {
    if (view === "visual") {
      if (this.instance) this.instance.reload()
      else this.mountVisual()
    } else if (view === "fill") {
      this.mountFill()
    } else {
      this.source.dispatchEvent(new Event("eventletter:reload"))
    }
  },

  show(view) {
    if (view === this.view && this.el.dataset.failed !== "true") return
    delete this.el.dataset.failed
    this.setView(view)
    this.mountView(view)
  },

  destroyed() {
    this.media?.removeEventListener("change", this.onMedia)
    this.instance?.destroy()
    this.fillInstance?.destroy()
  }
}
