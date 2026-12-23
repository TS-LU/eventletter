// Eventletter: says why the live parts do not work when the page was opened at
// an address the server does not accept (KeilaWeb.LiveOriginPlug).
export function watchLiveOrigin(socket) {
  let asked = false

  socket.onError(() => {
    const notice = document.getElementById("live-origin-notice")
    if (asked || !notice) return
    asked = true

    fetch("/live-origin", { method: "POST" })
      .then(response => {
        if (response.status === 403) notice.hidden = false
        // The server was reachable and accepts this address, or it was not
        // ready yet: ask again after the next failure.
        else asked = false
      })
      .catch(() => {
        asked = false
      })
  })
}
