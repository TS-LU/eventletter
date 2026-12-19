// Marks wide logos, so that the styles can size them.

function mark(img) {
  if (!img.naturalWidth || !img.naturalHeight) return
  if (img.naturalWidth / img.naturalHeight > 1.6) img.dataset.logoShape = "wide"
}

function start() {
  document.querySelectorAll("img[data-brand-logo]").forEach(img => {
    if (img.complete) mark(img)
    else img.addEventListener("load", () => mark(img), { once: true })
  })
}

if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start)
else start()
