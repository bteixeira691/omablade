import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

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

  function runHelper(args) {
    if (root.helper === "") return
    Quickshell.execDetached([root.helper].concat(args))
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

  // Global shortcuts work like omacast's: Hyprland dispatches
  // hl.dsp.global("omablade:<name>") straight to this long-lived plugin.
  GlobalShortcut {
    appid: "omablade"
    name: "toggle"
    description: "Toggle Omablade"
    onPressed: root.runHelper(["--toggle"])
  }

  GlobalShortcut {
    appid: "omablade"
    name: "capture"
    description: "Open Omablade capture menu"
    onPressed: root.runHelper(["run", "ext:omarchy/trigger-capture", "--reveal"])
  }

  GlobalShortcut {
    appid: "omablade"
    name: "toggle_menu"
    description: "Open Omablade toggle menu"
    onPressed: root.runHelper(["run", "ext:omarchy/trigger-toggle", "--reveal"])
  }

  GlobalShortcut {
    appid: "omablade"
    name: "hardware"
    description: "Open Omablade hardware menu"
    onPressed: root.runHelper(["run", "ext:omarchy/trigger-hardware", "--reveal"])
  }

  GlobalShortcut {
    appid: "omablade"
    name: "theme"
    description: "Open Omablade theme picker"
    onPressed: root.runHelper(["run", "ext:omarchy/appearance-theme"])
  }

  GlobalShortcut {
    appid: "omablade"
    name: "system"
    description: "Open Omablade system menu"
    onPressed: root.runHelper(["run", "ext:omarchy/system", "--reveal"])
  }

  GlobalShortcut {
    appid: "omablade"
    name: "clipboard"
    description: "Open Omablade clipboard history"
    onPressed: root.runHelper(["switchblade://mode/clipboard"])
  }

  GlobalShortcut {
    appid: "omablade"
    name: "emoji"
    description: "Open Omablade emoji picker"
    onPressed: root.runHelper(["switchblade://mode/emoji"])
  }

  IpcHandler {
    target: "omablade"

    function toggle(): string {
      root.runHelper(["--toggle"])
      return "toggled"
    }

    function show(): string {
      root.open("{}")
      return "shown"
    }

    function hide(): string {
      root.close()
      return "hidden"
    }

    function isOpen(): string {
      return root.opened ? "true" : "false"
    }

    function ping(): string {
      return "ok"
    }
  }
}
