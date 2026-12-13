// An uploaded logo is a picture, so the styles cannot know its colours. Mark
// logos that are mostly dark on a transparent ground, and wide ones.

const SIZE = 64

function luminance(r, g, b) {
  const linear = v => {
    v /= 255
    return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
  }
  return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
}

function tone(img) {
  const ratio = img.naturalWidth / img.naturalHeight
  const canvas = document.createElement("canvas")
  canvas.width = ratio >= 1 ? SIZE : Math.max(1, Math.round(SIZE * ratio))
  canvas.height = ratio >= 1 ? Math.max(1, Math.round(SIZE / ratio)) : SIZE
  const context = canvas.getContext("2d")
  context.drawImage(img, 0, 0, canvas.width, canvas.height)
  const { data } = context.getImageData(0, 0, canvas.width, canvas.height)

  let opaque = 0
  let dark = 0
  for (let i = 0; i < data.length; i += 4) {
    if (data[i + 3] < 128) continue
    opaque++
    // Below about 3:1 against the dark surfaces.
    if (luminance(data[i], data[i + 1], data[i + 2]) < 0.12) dark++
  }
  const transparent = 1 - opaque / (data.length / 4)
  // A logo with its own ground, or a light one, needs nothing behind it.
  return transparent > 0.05 && dark > opaque / 2 ? "dark" : "other"
}

function mark(img) {
  if (!img.naturalWidth || !img.naturalHeight) return
  if (img.naturalWidth / img.naturalHeight > 1.6) img.dataset.logoShape = "wide"
  try {
    img.dataset.logoTone = tone(img)
  } catch (_error) {
    // A logo from another origin cannot be read; it stays as it is.
  }
}

function start() {
  document.querySelectorAll("img[data-brand-logo]").forEach(img => {
    if (img.complete) mark(img)
    else img.addEventListener("load", () => mark(img), { once: true })
  })
}

if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start)
else start()
