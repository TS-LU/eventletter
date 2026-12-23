// Eventletter: inserts blocks, such as an event, after the block with the
// cursor or at the end. The block editor has no undo of its own, so the blocks
// can be taken out again.
import { registerBlockTarget } from "../../editor/insert-block.js"

const outerBlocks = (place) => [...(place.querySelector(".codex-editor__redactor")?.children ?? [])]

const isEmptyParagraph = (block) => block?.name === "paragraph" && block.isEmpty

export function insertEditorBlocks(editor, place) {
  let last = null
  place.addEventListener("focusin", ({ target }) => {
    last = outerBlocks(place).find((block) => block.contains(target)) ?? last
  })

  registerBlockTarget(place, ({ content }, { atCursor }) => {
    const { blocks } = editor
    // Before the editor is ready
    if (!blocks) return false

    const count = blocks.getBlocksCount()
    const current = atCursor ? outerBlocks(place).indexOf(last) : -1
    let index = current >= 0 ? current + 1 : count
    if (isEmptyParagraph(blocks.getBlockByIndex(index - 1))) {
      index -= 1
      blocks.delete(index)
      // The editor fills up with an empty paragraph when nothing is left
      if (count === 1 && blocks.getBlocksCount() === 1) index = 0
    }

    const ids = content.map(({ type, data }, i) => blocks.insert(type, data, {}, index + i, false).id)
    blocks.getBlockByIndex(index).holder.scrollIntoView({ block: "center" })

    return {
      undo() {
        const places = ids.map((id) => blocks.getBlockIndex(id)).filter((place) => place >= 0)
        places.sort((a, b) => b - a).forEach((place) => blocks.delete(place))
        return places.length > 0
      }
    }
  })
}
