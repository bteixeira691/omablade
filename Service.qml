import QtQuick
import Quickshell

// Keeps the Omablade daemon available whenever the plugin is enabled, and installs a managed
// desktop entry so Super+Space (the Omarchy menu) can find and open Omablade too. The entry is
// removed on disable/remove; user configuration is never touched by this service.
QtObject {
  id: root

  function localPath(url) {
    var p = String(url).replace(/^file:\/\//, "")
    try { return decodeURIComponent(p) } catch (e) { return p }
  }

  readonly property string helper: localPath(Qt.resolvedUrl("bin/omablade-ctl"))
  property bool installed: false

  Component.onCompleted: {
    if (root.helper === "") return
    root.installed = true
    Quickshell.execDetached([root.helper, "--ensure"])
    Quickshell.execDetached([root.helper, "--install-desktop"])
  }

  Component.onDestruction: {
    if (!root.installed) return
    Quickshell.execDetached([root.helper, "--remove-desktop"])
  }
}
