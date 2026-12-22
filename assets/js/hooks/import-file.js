// Eventletter: a chosen file does not survive a reconnect of the live page.
// Remember that there was one and tell the page once the connection is back.
export const ImportFile = {
  disconnected() {
    // A notice that is still showing counts too: the connection can drop again
    // before a new file is chosen.
    this.hadFile =
      this.hadFile ||
      this.el.dataset.selected === "true" ||
      this.el.querySelector("#import-selection-lost") !== null
  },
  reconnected() {
    if (!this.hadFile) return
    this.pushEvent("selection_lost", {}, () => (this.hadFile = false))
  }
}
