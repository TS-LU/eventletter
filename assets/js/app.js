import "alpinejs"

// webpack automatically bundles all modules in your
// entry points. Those entry points can be configured
// in "webpack.config.js".
//
// Import deps with the dep name or local files with a relative path, for example:
//
//     import {Socket} from "phoenix"
//     import socket from "./socket"
//
import "phoenix_html"
import NProgress from "nprogress"
import { Socket } from "phoenix"
import { LiveSocket } from "phoenix_live_view"

import * as CampaignEditLiveHooks from "./hooks/campaign-edit-live"
import { CampaignSettingsDialogHook } from "./hooks/campaign-settings-dialog"
import { BlockNotes } from "./editor/block-dialogs" // Eventletter: insert events and polls into a newsletter
import CampaignStatsChartHook from "./hooks/campaign-stats-chart"
import * as ContactsTable from "./hooks/contacts-table"
import * as DateTimeHooks from "./hooks/date-time"
import { FileManager } from "./hooks/file_manager"
import { FormFieldKey } from "./hooks/form-field-key"
import { ImportFile } from "./hooks/import-file" // Eventletter: file lost on reconnect
import { RememberUnsaved } from "./hooks/remember-unsaved"
import { Sortable } from "./hooks/sortable"
import "./hooks/brand-logo" // Eventletter: dark and wide logos
import "./hooks/poll-dates" // Eventletter: date rows of the date poll form (ADR 0011)
import "./hooks/poll-choices" // Eventletter: options of a choice (ADR 0029)
import "./hooks/poll-editor" // Eventletter: sorting, calendar and preview of the poll form
import "./hooks/attendance" // Eventletter: search on the attendance list
import "./hooks/whats-new" // Eventletter: "What's new" window after an update
import "./hooks/notice-gate" // Eventletter: text to read to the end before acknowledging (ADR 0033)
import "./hooks/eventletter-menu" // Eventletter: side menu in collapsible groups
import "./hooks/eventletter-theme" // Eventletter: light and dark interface
import { watchLiveOrigin } from "./hooks/live-origin" // Eventletter: refused live connection
import "./hooks/password-toggle" // Eventletter: show the password on the sign-in page
import "./editor/insert-at-cursor" // Eventletter: insert text at the cursor (ADR 0017)
import "./editor/placeholder-buttons" // Eventletter: buttons for placeholders such as %Vorname%
import { VisualMjmlEditor } from "./hooks/visual-editor" // Eventletter: visual editor (ADR 0017)

const Hooks = {
  ...DateTimeHooks,
  ...CampaignEditLiveHooks,
  ...ContactsTable,
  FileManager,
  RememberUnsaved,
  BlockNotes,
  FormFieldKey,
  ImportFile,
  Sortable,
  CampaignSettingsDialogHook,
  CampaignStatsChartHook,
  VisualMjmlEditor
}

// Make hooks available globally
window.Hooks = Hooks

let csrfTokenTag = document.querySelector("meta[name='csrf-token']")
let csrfToken = csrfTokenTag ? csrfTokenTag.getAttribute("content") : null
let liveSocket = new LiveSocket("/live", Socket, {
  params: { _csrf_token: csrfToken },
  hooks: Hooks,
  dom: {
    onBeforeElUpdated(from, to) {
      if (from.__x) window.Alpine.clone(from.__x, to)

      if (from instanceof HTMLDetailsElement && to instanceof HTMLDetailsElement) {
        to.open = from.open
      }
    }
  }
})

// Show progress bar on live navigation and form submits
window.addEventListener("phx:page-loading-start", info => NProgress.start())
window.addEventListener("phx:page-loading-stop", info => NProgress.done())

// connect if there are any LiveViews on the page
watchLiveOrigin(liveSocket.getSocket())
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket
