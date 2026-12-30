import QtQuick
import Quickshell
import Quickshell.Io

// Bridge between Omarchy shell's panel surface and the native Omablade window.
// It renders nothing; open/close forward to the helper and a poll keeps the
// shell's open-panel state in sync when the user dismisses Omablade natively.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property double openedAtMs: 0

  readonly property string pluginId: "io.github.bteixeira691.omablade"
  readonly property int pollInterval: 500

  function localPath(url) {
    var p = String(url).replace(/^file:\/\//, "")
    try { return decodeURIComponent(p) } catch (e) { return p }
  }

  readonly property string helper: localPath(Qt.resolvedUrl("bin/omablade-ctl"))

  function open(payloadJson) {
    if (root.helper !== "") Quickshell.execDetached([root.helper, "--show"])
    root.openedAtMs = Date.now()
    root.opened = true
    visibilityTimer.restart()
  }

  function close() {
    if (root.helper !== "") Quickshell.execDetached([root.helper, "--hide"])
    root.opened = false
    root.openedAtMs = 0
    visibilityTimer.stop()
  }

  function ping() {
    return "ok"
  }

  function handleStatus(text) {
    if (!root.opened) return
    var status
    try {
      status = JSON.parse(String(text))
    } catch (e) {
      return
    }
    if (!status) return
    var visible
    if (status.data && typeof status.data === "object" && status.data.visible !== undefined)
      visible = status.data.visible
    else if (status.visible !== undefined)
      visible = status.visible
    if (visible !== false) return
    // `--show` may cold-start the daemon; do not close the shell panel while it is still starting.
    if (Date.now() - root.openedAtMs < 2500) return
    try {
      if (root.shell && typeof root.shell.hide === "function")
        root.shell.hide((root.manifest && root.manifest.id) || root.pluginId)
    } catch (e) {}
  }

  Timer {
    id: visibilityTimer
    interval: root.pollInterval
    repeat: true
    running: false
    onTriggered: {
      if (!root.opened || root.helper === "" || statusProc.running) return
      statusProc.running = true
    }
  }

  Process {
    id: statusProc
    command: root.helper === "" ? [] : [root.helper, "ctl", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.handleStatus(text)
    }
  }
}
