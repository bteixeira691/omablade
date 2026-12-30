import QtQuick
import Quickshell

// Keeps the Omablade daemon available whenever the plugin is enabled, and installs a managed
// desktop entry so Super+Space (the Omarchy menu) can find and open Omablade too. The entry stays
// installed across plugin reloads; `omablade-ctl uninstall` removes it. User configuration is
// never touched by this service.
QtObject {
  id: root

  function localPath(url) {
    var p = String(url).replace(/^file:\/\//, "")
    try { return decodeURIComponent(p) } catch (e) { return p }
  }

  readonly property string helper: localPath(Qt.resolvedUrl("bin/omablade-ctl"))

  Component.onCompleted: {
    if (root.helper === "") return
    Quickshell.execDetached([root.helper, "--ensure"])
    Quickshell.execDetached([root.helper, "--install-desktop"])
  }
}
